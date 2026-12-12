using System.IO;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Kiberkit.Windows.Wpf;

public partial class App : System.Windows.Application
{
    protected override void OnStartup(StartupEventArgs e)
    {
        var selfIndex = Array.IndexOf(e.Args, "--selftest");
        if (selfIndex >= 0)
        {
            var outIndex = Array.IndexOf(e.Args, "--out");
            var outPath = outIndex >= 0 && outIndex + 1 < e.Args.Length
                ? e.Args[outIndex + 1]
                : Path.Combine(Path.GetTempPath(), "kk-mini-selftest.txt");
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

    private static void RenderScreenshot(string path)
    {
        Environment.SetEnvironmentVariable("KK_MINI_NO_REFRESH", "1");

        var window = new MainWindow
        {
            Width = 920,
            Height = 640,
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
