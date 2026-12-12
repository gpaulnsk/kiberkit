using System.Diagnostics;
using System.Security.Principal;

namespace Kiberkit.Core.Windows.Security;

public static class LocalKeyProtector
{
    /// <summary>
    /// Restricts data/wg-private.key to the current user (read/write), like
    /// Protect-MiniLocalKey. Returns false when the file is missing or icacls fails.
    /// </summary>
    public static bool Protect(string keyPath)
    {
        if (!File.Exists(keyPath)) return false;
        try
        {
            var user = WindowsIdentity.GetCurrent().Name;
            var startInfo = new ProcessStartInfo("icacls.exe")
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            foreach (var argument in new[] { keyPath, "/inheritance:r", "/grant:r", user + ":(R,W)" })
                startInfo.ArgumentList.Add(argument);

            using var process = Process.Start(startInfo);
            if (process is null) return false;
            process.WaitForExit(5000);
            return process.ExitCode == 0;
        }
        catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or InvalidOperationException)
        {
            return false;
        }
    }
}
