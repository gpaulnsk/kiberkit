Option Explicit
Dim sh, rc
Set sh = CreateObject("WScript.Shell")
rc = sh.Run("""C:\Program Files\nodejs\node.exe"" ""C:\OpenCode\Kiberkit-Mini\tools\update_1c_page.mjs""", 0, True)
WScript.Quit rc
