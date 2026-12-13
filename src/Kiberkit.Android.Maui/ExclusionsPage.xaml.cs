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
        var excluded = VpnExclusions.Load();
        var apps = manager.GetInstalledApplications(PackageInfoFlags.MetaData)
            .Where(app => app.PackageName is not null && manager.GetLaunchIntentForPackage(app.PackageName) is not null)
            .Select(app => new AppItem
            {
                Package = app.PackageName!,
                Label = manager.GetApplicationLabel(app)?.ToString() ?? app.PackageName!,
                Excluded = excluded.Contains(app.PackageName!),
            })
            .OrderBy(app => app.Label, StringComparer.CurrentCultureIgnoreCase);

        foreach (var app in apps) _items.Add(app);
    }

    private void Excluded_Changed(object? sender, CheckedChangedEventArgs e)
    {
        if (sender is not CheckBox { BindingContext: AppItem item }) return;
        item.Excluded = e.Value;
        VpnExclusions.Set(item.Package, e.Value);
    }
}

public sealed class AppItem
{
    public string Package { get; set; } = string.Empty;
    public string Label { get; set; } = string.Empty;
    public bool Excluded { get; set; }
}
