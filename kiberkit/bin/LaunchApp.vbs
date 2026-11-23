' KiberPortal Kit - start KiberportalX with a captured app log (created by the kit)
' Runs app-launch.ps1 hidden as the current user; no UAC.
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
bin = fso.GetParentFolderName(WScript.ScriptFullName)
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File """ & bin & "\app-launch.ps1""", 0, False
