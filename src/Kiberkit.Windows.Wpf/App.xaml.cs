using System.Diagnostics;
using System.IO;
using System.Text;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Kiberkit.Core.Runtime;
using Kiberkit.Core.Update;
using Microsoft.Win32;

namespace Kiberkit.Windows.Wpf;

public partial class App : System.Windows.Application
{
    protected override void OnStartup(StartupEventArgs e)
    {
        if (e.Args.Contains("--exit"))
        {
            try
            {
                using var signal = EventWaitHandle.OpenExisting("Kiberkit.Exit");
                signal.Set();
            }
            catch (Exception)
            {
            }

            Shutdown(0);
            return;
        }

        RegisterProtocol();
        var joinArg = e.Args.FirstOrDefault(a => a.StartsWith("kiberkit://enroll", StringComparison.OrdinalIgnoreCase));
        if (!string.IsNullOrWhiteSpace(joinArg))
        {
            try
            {
                var root = ClientPaths.RootFromEnvironment();
                var dataDir = Path.Combine(root, "data");
                Directory.CreateDirectory(dataDir);
                File.WriteAllText(Path.Combine(dataDir, "pending-join.txt"), joinArg, new UTF8Encoding(false));
                var handedOff = false;
                try
                {
                    using var signal = EventWaitHandle.OpenExisting("Kiberkit.Join");
                    signal.Set();
                    handedOff = true;
                }
                catch (Exception)
                {
                }
                if (handedOff)
                {
                    Shutdown(0);
                    return;
                }
            }
            catch (Exception)
            {
            }
        }

        var importIndex = Array.IndexOf(e.Args, "--import-transfer");
        if (importIndex >= 0 && importIndex + 1 < e.Args.Length)
        {
            try
            {
                Kiberkit.Core.Enrollment.ClientTransferImporter.ImportFile(
                    Kiberkit.Core.Runtime.ClientPaths.RootFromEnvironment(), e.Args[importIndex + 1]);
            }
            catch (Exception ex)
            {
                try
                {
                    var root = Kiberkit.Core.Runtime.ClientPaths.RootFromEnvironment();
                    var logs = Path.Combine(root, "logs");
                    Directory.CreateDirectory(logs);
                    File.AppendAllText(Path.Combine(logs, "transfer-import.log"),
                        $"{DateTime.Now:o} import failed: {ex.Message}{Environment.NewLine}");
                }
                catch (IOException)
                {
                }
                Shutdown(2);
                return;
            }
        }

        var applyIndex = Array.IndexOf(e.Args, "--apply-update");
        if (applyIndex >= 0 && applyIndex + 1 < e.Args.Length)
        {
            var zip = e.Args[applyIndex + 1];
            var targetIndex = Array.IndexOf(e.Args, "--target");
            var target = targetIndex >= 0 && targetIndex + 1 < e.Args.Length
                ? e.Args[targetIndex + 1]
                : (applyIndex + 2 < e.Args.Length ? e.Args[applyIndex + 2] : AppContext.BaseDirectory);

            var pidIndex = Array.IndexOf(e.Args, "--wait-pid");
            var waitPid = pidIndex >= 0 && pidIndex + 1 < e.Args.Length && int.TryParse(e.Args[pidIndex + 1], out var value)
                ? value
                : 0;

            ApplyUpdate(zip, target, waitPid, e.Args.Contains("--restart"));
            return;
        }

        var selfIndex = Array.IndexOf(e.Args, "--selftest");
        if (selfIndex >= 0)
        {
            var outIndex = Array.IndexOf(e.Args, "--out");
            var outPath = outIndex >= 0 && outIndex + 1 < e.Args.Length
                ? e.Args[outIndex + 1]
                : Path.Combine(Path.GetTempPath(), "kk-selftest.txt");
            var exit = Task.Run(() => SelfTest.RunAsync(outPath)).GetAwaiter().GetResult();
            Shutdown(exit);
            return;
        }

        var index = Array.IndexOf(e.Args, "--screenshot");
        if (index >= 0 && index + 1 < e.Args.Length)
        {
            RenderScreenshot(e.Args[index + 1]);
            Shutdown();
            return;
        }

        base.OnStartup(e);
    }

    private static void RegisterProtocol()
    {
        try
        {
            var exe = Environment.ProcessPath;
            if (string.IsNullOrWhiteSpace(exe) || !exe.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(Path.GetFileName(exe), "dotnet.exe", StringComparison.OrdinalIgnoreCase))
                return;
            using var key = Registry.CurrentUser.CreateSubKey(@"Software\Classes\kiberkit");
            key.SetValue(string.Empty, "URL:Kiberkit enrollment");
            key.SetValue("URL Protocol", string.Empty);
            using var icon = key.CreateSubKey("DefaultIcon");
            icon.SetValue(string.Empty, "\"" + exe + "\",0");
            using var command = key.CreateSubKey(@"shell\open\command");
            command.SetValue(string.Empty, "\"" + exe + "\" \"%1\"");
        }
        catch (Exception)
        {
        }
    }

    private void ApplyUpdate(string zip, string target, int waitPid, bool restart)
    {
        try
        {
            if (waitPid > 0)
            {
                try
                {
                    using var process = Process.GetProcessById(waitPid);
                    process.WaitForExit(60000);
                }
                catch (ArgumentException)
                {
                }
            }

            Thread.Sleep(1200);
            var result = new UpdateApplier().Apply(zip, target);
            File.AppendAllText(Path.Combine(target, "update.log"),
                $"{DateTime.Now:o} updated {result.Version} files={result.FilesCopied} backup={result.BackupDirectory}{Environment.NewLine}");

            if (restart) Process.Start(new ProcessStartInfo(Path.Combine(target, "Kiberkit.Windows.Wpf.exe")) { UseShellExecute = true });
            Shutdown(0);
        }
        catch (Exception ex)
        {
            try
            {
                File.AppendAllText(Path.Combine(target, "update.log"), $"{DateTime.Now:o} FAILED {ex.Message}{Environment.NewLine}");
            }
            catch (IOException)
            {
            }
            Shutdown(1);
        }
    }

    private static void RenderScreenshot(string path)
    {
        Environment.SetEnvironmentVariable("KK_CLIENT_NO_REFRESH", "1");

        var window = new MainWindow
        {
            WindowStyle = WindowStyle.None,
            ShowInTaskbar = false,
            Left = -20000,
            Top = -20000,
        };

        window.Show();
        for (var pass = 0; pass < 3; pass++)
        {
            window.UpdateLayout();
            window.Dispatcher.Invoke(() => { }, DispatcherPriority.ApplicationIdle);
        }

        var bitmap = new RenderTargetBitmap(
            Math.Max(1, (int)window.ActualWidth),
            Math.Max(1, (int)window.ActualHeight),
            96, 96, PixelFormats.Pbgra32);
        bitmap.Render(window);

        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));

        var full = Path.GetFullPath(path);
        var directory = Path.GetDirectoryName(full);
        if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);
        using (var stream = File.Create(full)) encoder.Save(stream);

        window.Close();
    }
}
