using System.Collections.ObjectModel;
using Android.Content.PM;

namespace Kiberkit.Android.Maui;

public partial class ExclusionsPage : ContentPage
{
    private readonly ObservableCollection<AppItem> _items = new();

    public ExclusionsPage()
    {
        InitializeComponent();
        AppsView.ItemsSource = _items;
        LoadApps();
    }

    private void LoadApps()
    {
        var manager = Platform.AppContext.PackageManager!;
        var self = Platform.AppContext.PackageName;
        var included = VpnAllowlist.Load();
        var defaults = VpnAllowlist.Defaults.ToHashSet(StringComparer.Ordinal);
        var apps = manager.GetInstalledApplications(PackageInfoFlags.MetaData)
            .Where(app => app.PackageName is not null
                          && app.PackageName != self
                          && manager.GetLaunchIntentForPackage(app.PackageName) is not null
                          && (defaults.Contains(app.PackageName) || (app.Flags & ApplicationInfoFlags.System) == 0))
            .Select(app => new AppItem
            {
                Package = app.PackageName!,
                Label = manager.GetApplicationLabel(app)?.ToString() ?? app.PackageName!,
                Included = included.Contains(app.PackageName!),
            })
            .OrderBy(app => app.Label, StringComparer.CurrentCultureIgnoreCase);

        foreach (var app in apps) _items.Add(app);
    }

    private void Included_Changed(object? sender, CheckedChangedEventArgs e)
    {
        if (sender is not CheckBox { BindingContext: AppItem item }) return;
        item.Included = e.Value;
        VpnAllowlist.Set(item.Package, e.Value);
    }
}

public sealed class AppItem
{
    public string Package { get; set; } = string.Empty;
    public string Label { get; set; } = string.Empty;
    public bool Included { get; set; }
}
