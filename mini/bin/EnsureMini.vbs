' EnsureMini.vbs - start the Kiberkit Mini tray if it is missing.
' Runs from Task Scheduler through wscript.exe, so it never opens a console.

Option Explicit

Dim fso, root, svc, procs, p, cmd, found, sh, vbs
Set fso = CreateObject("Scripting.FileSystemObject")
root = fso.GetParentFolderName(fso.GetParentFolderName(WScript.ScriptFullName))
Set svc = GetObject("winmgmts:\\.\root\cimv2")
Set procs = svc.ExecQuery("SELECT CommandLine FROM Win32_Process WHERE Name='powershell.exe'")

found = False
For Each p In procs
    cmd = ""
    On Error Resume Next
    cmd = p.CommandLine
    On Error GoTo 0
    If InStr(1, cmd, "KiberkitMini.ps1", vbTextCompare) > 0 And InStr(1, cmd, "-Command", vbTextCompare) = 0 Then
        found = True
        Exit For
    End If
Next

If Not found Then
    vbs = root & "\bin\LaunchMini.vbs"
    If fso.FileExists(vbs) Then
        Set sh = CreateObject("WScript.Shell")
        sh.Run "wscript.exe //B """ & vbs & """", 0, False
    End If
End If
