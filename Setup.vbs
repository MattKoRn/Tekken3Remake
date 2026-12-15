Option Explicit
Dim shell, fs, root, toolsFolder, logFolder, logPath, setupPath, psPath, command, script, result, arg, flags
Set shell = CreateObject("WScript.Shell")
Set fs = CreateObject("Scripting.FileSystemObject")
root = fs.GetParentFolderName(WScript.ScriptFullName)
shell.CurrentDirectory = root
toolsFolder = fs.BuildPath(root, ".tools")
If Not fs.FolderExists(toolsFolder) Then fs.CreateFolder toolsFolder
logFolder = fs.BuildPath(toolsFolder, "setup-logs")
If Not fs.FolderExists(logFolder) Then fs.CreateFolder logFolder
logPath = fs.BuildPath(logFolder, "hidden-setup-" & fs.GetTempName & ".log")
setupPath = fs.BuildPath(root, "tools\setup_windows.ps1")
psPath = shell.ExpandEnvironmentStrings("%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe")
flags = ""
For Each arg In WScript.Arguments
    Select Case LCase(arg)
        Case "-selftest", "-forceconvert", "-forceimport", "-nolaunch"
            flags = flags & " " & arg
        Case Else
            MsgBox "Unknown setup option: " & arg, 48, "Tekken 3 NEAT setup"
            WScript.Quit 2
    End Select
Next
script = "& " & PSLiteral(setupPath) & flags & " *> " & PSLiteral(logPath) & "; exit $LASTEXITCODE"
command = Chr(34) & psPath & Chr(34) & " -NoProfile -STA -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -Command " & Chr(34) & script & Chr(34)
result = shell.Run(command, 0, True)
If result <> 0 Then
    MsgBox "Setup failed (" & result & "). Diagnostic log:" & vbCrLf & logPath & vbCrLf & "Run Setup.bat for visible diagnostics.", 48, "Tekken 3 NEAT setup"
Else
    If InStr(1, flags, "-selftest", 1) > 0 Then
        MsgBox "Setup self-test passed. Log: " & logPath, 64, "Tekken 3 NEAT setup"
    ElseIf InStr(1, flags, "-nolaunch", 1) > 0 Then
        MsgBox "Setup complete. Desktop shortcuts refreshed.", 64, "Tekken 3 NEAT setup"
    End If
End If
WScript.Quit result

Function PSLiteral(value)
    PSLiteral = "'" & Replace(value, "'", "''") & "'"
End Function
