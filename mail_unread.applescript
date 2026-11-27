-- Prints unread inbox messages from the last 3 days: sender<TAB>subject<TAB>date, newest first (max 15).
tell application "Mail"
	set cutoff to (current date) - (3 * days)
	set msgs to (messages of inbox whose read status is false and date received > cutoff)
	set total to count of msgs
	set out to "TOTAL" & tab & total & tab & (count of accounts) & tab & (count of messages of inbox) & linefeed
	set n to total
	if n > 15 then set n to 15
	repeat with i from 1 to n
		set m to item i of msgs
		set out to out & (sender of m) & tab & (subject of m) & tab & ((date received of m) as «class isot» as string) & linefeed
	end repeat
	return out
end tell
