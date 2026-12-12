using Microsoft.Win32;

namespace Kiberkit.Core.Windows.Startup;

public static class Autostart
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

    public static void Set(string name, string command)
    {
        if (string.IsNullOrWhiteSpace(name)) throw new ArgumentException("name is required", nameof(name));
        if (string.IsNullOrWhiteSpace(command)) throw new ArgumentException("command is required", nameof(command));

        using var key = Registry.CurrentUser.CreateSubKey(RunKey, writable: true)
            ?? throw new InvalidOperationException("cannot open Run key");
        key.SetValue(name, command);
    }

    public static void Remove(string name)
    {
        using var key = Registry.CurrentUser.OpenSubKey(RunKey, writable: true);
        key?.DeleteValue(name, throwOnMissingValue: false);
    }

    public static bool IsEnabled(string name, string? expectedCommand = null)
    {
        using var key = Registry.CurrentUser.OpenSubKey(RunKey);
        var value = key?.GetValue(name) as string;
        if (string.IsNullOrEmpty(value)) return false;
        return expectedCommand is null || string.Equals(value, expectedCommand, StringComparison.OrdinalIgnoreCase);
    }
}
