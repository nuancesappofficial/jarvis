-- usage: osascript mail_search.applescript "<keyword>" <days> [<n: print body of result n>]
-- Searches every inbox (all accounts, read and unread) by sender or subject.
on run argv
	set q to item 1 of argv
	set d to 30
	if (count of argv) > 1 then set d to (item 2 of argv) as integer
	set wantBody to 0
	if (count of argv) > 2 then set wantBody to (item 3 of argv) as integer
	tell application "Mail"
		set cutoff to (current date) - (d * days)
		set msgs to (messages of inbox whose date received > cutoff and (sender contains q or subject contains q))
		set n to count of msgs
		if wantBody > 0 then
			if wantBody > n then return "No result #" & wantBody
			set m to item wantBody of msgs
			set b to content of m
			if (length of b) > 3000 then set b to text 1 thru 3000 of b
			return "FROM: " & (sender of m) & linefeed & "SUBJECT: " & (subject of m) & linefeed & "DATE: " & ((date received of m) as «class isot» as string) & linefeed & linefeed & b
		end if
		set out to "MATCHES" & tab & n & linefeed
		if n > 25 then set n to 25
		repeat with i from 1 to n
			set m to item i of msgs
			set acct to ""
			try
				set acct to name of account of mailbox of m
			end try
			if read status of m then
				set readMark to "read"
			else
				set readMark to "UNREAD"
			end if
			set out to out & "#" & i & tab & ((date received of m) as «class isot» as string) & tab & readMark & tab & acct & tab & (sender of m) & tab & (subject of m) & linefeed
		end repeat
		return out
	end tell
end run
