using System.IO;

namespace Kiberkit.Android.Maui;

/// <summary>Small persisted app preferences (files/vpn).</summary>
public static class AppSettings
{
    private static string AutostartPath
    {
        get
        {
            var dir = Path.Combine(Platform.AppContext.FilesDir!.AbsolutePath, "vpn");
            Directory.CreateDirectory(dir);
            return Path.Combine(dir, "autostart.txt");
        }
    }

    public static bool Autostart
    {
        get
        {
            try
            {
                return File.Exists(AutostartPath) && File.ReadAllText(AutostartPath).Trim() == "1";
            }
            catch (Exception)
            {
                return false;
            }
        }
        set
        {
            try
            {
                File.WriteAllText(AutostartPath, value ? "1" : "0");
            }
            catch (Exception)
            {
            }
        }
    }
}
