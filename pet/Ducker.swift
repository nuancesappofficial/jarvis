// "Push the music back" while Jarvis speaks: taps other apps' audio with a Core Audio
// process tap (muting the original), and replays it quieter + low-passed (sounds farther away).
import CoreAudio
import AudioToolbox
import Foundation
import Darwin

private func addr(_ sel: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
  AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
}
private func prop<T>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector, _ def: T) -> T {
  var a = addr(sel); var size = UInt32(MemoryLayout<T>.size); var v = def
  return AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &v) == noErr ? v : def
}
private func stringProp(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String {
  var a = addr(sel); var size = UInt32(MemoryLayout<CFString?>.size); var v: Unmanaged<CFString>?
  guard AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &v) == noErr, let s = v else { return "" }
  return s.takeRetainedValue() as String
}

struct AudioProc { let id: AudioObjectID; let pid: pid_t; let bundle: String; let name: String; let playing: Bool }

func audioProcesses() -> [AudioProc] {
  var a = addr(kAudioHardwarePropertyProcessObjectList); var size: UInt32 = 0
  let sys = AudioObjectID(kAudioObjectSystemObject)
  guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &size) == noErr else { return [] }
  var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
  guard AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &ids) == noErr else { return [] }
  return ids.map { id in
    let pid: pid_t = prop(id, kAudioProcessPropertyPID, 0)
    var buf = [CChar](repeating: 0, count: 4096)
    let path = proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
    return AudioProc(id: id, pid: pid, bundle: stringProp(id, kAudioProcessPropertyBundleID),
                     name: (path as NSString).lastPathComponent,
                     playing: prop(id, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0)
  }
}

final class Ducker {
  static let shared = Ducker()
  private var tapID = AudioObjectID(kAudioObjectUnknown)
  private var aggID = AudioObjectID(kAudioObjectUnknown)
  private var procID: AudioDeviceIOProcID?
  private let q = DispatchQueue(label: "jarvis.ducker", qos: .userInteractive)
  private var teardown: DispatchWorkItem?
  // shared with the real-time audio thread
  private let target = UnsafeMutablePointer<Float>.allocate(capacity: 1)
  private let level = UnsafeMutablePointer<Float>.allocate(capacity: 1)
  private let lp = UnsafeMutablePointer<Float>.allocate(capacity: 16)

  var duckGain: Float = 0.22        // music volume while Jarvis talks
  var muffledCutoff: Float = 1800   // Hz; lower = farther away

  init() { target.pointee = 0; level.pointee = 0; lp.initialize(repeating: 0, count: 16) }

  func duck(_ on: Bool) {
    if on {
      teardown?.cancel(); teardown = nil
      if tapID == kAudioObjectUnknown { start() }
      target.pointee = 1
    } else {
      target.pointee = 0
      let w = DispatchWorkItem { [weak self] in self?.stop() }
      teardown = w
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: w)  // let the ramp-up finish
    }
  }

  private func isExcluded(_ p: AudioProc) -> Bool {
    let me = ProcessInfo.processInfo.processIdentifier
    let b = p.bundle.lowercased(), n = p.name.lowercased()
    return p.pid == me || n == "say" || n == "afplay" || b.contains("speech") || n.contains("speech") || n == "coreaudiod"
  }

  private func start() {
    let targets = audioProcesses().filter { $0.playing && !isExcluded($0) }.map(\.id)
    guard !targets.isEmpty else { return }

    let desc = CATapDescription(stereoMixdownOfProcesses: targets)
    desc.uuid = UUID(); desc.isPrivate = true; desc.muteBehavior = .mutedWhenTapped
    guard AudioHardwareCreateProcessTap(desc, &tapID) == noErr else { tapID = kAudioObjectUnknown; return }

    let outDev: AudioDeviceID = prop(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, 0)
    let outUID = stringProp(outDev, kAudioDevicePropertyDeviceUID)
    let cfg: [String: Any] = [
      kAudioAggregateDeviceNameKey: "Jarvis Duck",
      kAudioAggregateDeviceUIDKey: UUID().uuidString,
      kAudioAggregateDeviceMainSubDeviceKey: outUID,
      kAudioAggregateDeviceIsPrivateKey: true,
      kAudioAggregateDeviceIsStackedKey: false,
      kAudioAggregateDeviceTapAutoStartKey: true,
      kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outUID]],
      kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
    ]
    guard AudioHardwareCreateAggregateDevice(cfg as CFDictionary, &aggID) == noErr else { stop(); return }

    let sr = Float(prop(aggID, kAudioDevicePropertyNominalSampleRate, Float64(48000)))
    let aMin = 1 - expf(-2 * .pi * muffledCutoff / sr)
    let target = self.target, level = self.level, lp = self.lp, gainLow = duckGain
    let step: Float = 1 / (0.25 * sr)   // 250 ms ramp
    for i in 0..<16 { lp[i] = 0 }

    let st = AudioDeviceCreateIOProcIDWithBlock(&procID, aggID, q) { _, inData, _, outData, _ in
      let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inData))
      let outs = UnsafeMutableAudioBufferListPointer(outData)
      guard let in0 = ins.first, let inRaw = in0.mData else {
        for o in outs { if let d = o.mData { memset(d, 0, Int(o.mDataByteSize)) } }; return
      }
      let inCh = max(Int(in0.mNumberChannels), 1)
      let inter = ins.count == 1
      let frames = Int(in0.mDataByteSize) / (4 * inCh)
      var lv = level.pointee; let tg = target.pointee
      var chBase = 0
      for o in outs {
        guard let od = o.mData?.assumingMemoryBound(to: Float.self) else { continue }
        let oc = max(Int(o.mNumberChannels), 1)
        let of = min(frames, Int(o.mDataByteSize) / (4 * oc))
        var l = lv
        for f in 0..<of {
          l += tg > l ? min(step, tg - l) : max(-step, tg - l)
          let g = 1 - (1 - gainLow) * l
          let a = 1 - (1 - aMin) * l
          for c in 0..<oc {
            let ch = chBase + c
            let x: Float
            if inter { x = inRaw.assumingMemoryBound(to: Float.self)[f * inCh + (ch % inCh)] }
            else { let b = ins[ch % ins.count]; x = b.mData?.assumingMemoryBound(to: Float.self)[f] ?? 0 }
            let k = ch & 15
            lp[k] += a * (x - lp[k])
            od[f * oc + c] = lp[k] * g
          }
        }
        if of < Int(o.mDataByteSize) / (4 * oc) { memset(od + of * oc, 0, (Int(o.mDataByteSize) / 4 - of * oc) * 4) }
        chBase += oc
        if o.mData == outs.last?.mData { lv = l }
      }
      level.pointee = lv
    }
    guard st == noErr, let pid = procID, AudioDeviceStart(aggID, pid) == noErr else { stop(); return }
  }

  private func stop() {
    if let p = procID, aggID != kAudioObjectUnknown { AudioDeviceStop(aggID, p); AudioDeviceDestroyIOProcID(aggID, p) }
    procID = nil
    if aggID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggID); aggID = kAudioObjectUnknown }
    if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID); tapID = kAudioObjectUnknown }
    level.pointee = 0
  }
}
