using System.IO;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Kiberkit.Admin.Wpf;

public partial class App : Application
{
    protected override void OnStartup(StartupEventArgs e)
    {
        var index = Array.IndexOf(e.Args, "--screenshot");
        if (index >= 0 && index + 1 < e.Args.Length)
        {
            var pageIndex = Array.IndexOf(e.Args, "--page");
            var page = pageIndex >= 0 && pageIndex + 1 < e.Args.Length ? e.Args[pageIndex + 1] : "overview";
            RenderScreenshot(e.Args[index + 1], page);
            Shutdown();
            return;
        }

        base.OnStartup(e);
    }

    private static void RenderScreenshot(string path, string page)
    {
        Environment.SetEnvironmentVariable("KK_ADMIN_NO_REFRESH", "1");

        var window = new MainWindow
        {
            Width = 1040,
            Height = 720,
            WindowStyle = WindowStyle.None,
            ShowInTaskbar = false,
            Left = -20000,
            Top = -20000,
        };

        window.Show();
        window.ShowPage(page);
        for (var pass = 0; pass < 3; pass++)
        {
            window.UpdateLayout();
            window.Dispatcher.Invoke(() => { }, DispatcherPriority.ApplicationIdle);
        }

        var width = Math.Max(1, (int)window.ActualWidth);
        var height = Math.Max(1, (int)window.ActualHeight);
        var bitmap = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(window);

        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));

        var full = Path.GetFullPath(path);
        var directory = Path.GetDirectoryName(full);
        if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);
        using (var stream = File.Create(full)) encoder.Save(stream);
        File.WriteAllText(Path.ChangeExtension(full, ".txt"), window.DescribeGrid());

        window.Close();
    }
}
