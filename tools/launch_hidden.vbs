Option Explicit
Dim shell, fs, command, argument, i, scriptPath
Set shell = CreateObject("WScript.Shell")
Set fs = CreateObject("Scripting.FileSystemObject")
scriptPath = fs.BuildPath(fs.GetParentFolderName(WScript.ScriptFullName), "launch_headless.ps1")
command = Quote(shell.ExpandEnvironmentStrings("%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe")) & " -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File " & Quote(scriptPath)
For i = 0 To WScript.Arguments.Count - 1
    argument = WScript.Arguments(i)
    command = command & " " & Quote(argument)
Next
' GUI script host, hidden child console, no visible command prompt.
shell.Run command, 0, False

Function Quote(value)
    ' Windows path components cannot contain quotes. Reject unexpected arguments.
    If InStr(value, Chr(34)) > 0 Then Err.Raise 5, "NEAT launcher", "Invalid quote in argument"
    ' Double trailing backslashes so the Windows parser sees the closing quote.
    Dim suffix, n
    suffix = ""
    For n = Len(value) To 1 Step -1
        If Mid(value, n, 1) <> "\" Then Exit For
        suffix = suffix & "\"
    Next
    Quote = Chr(34) & value & suffix & Chr(34)
End Function
