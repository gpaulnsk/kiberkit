using System.ComponentModel;
using Kiberkit.Core.Admin;
using Kiberkit.Core.Runtime;

namespace Kiberkit.Admin.Android;

public partial class MainPage : ContentPage
{
    private AdminMainViewModel? _vm;

    public MainPage()
    {
        InitializeComponent();
    }

    protected override async void OnAppearing()
    {
        base.OnAppearing();
        if (_vm is not null) return;
        try
        {
            var registryPath = Path.Combine(FileSystem.AppDataDirectory, "servers.json");
            var tokens = new AndroidAdminTokenStore();
            await AndroidAdminBootstrap.EnsureAsync(registryPath, tokens);
            _vm = new AdminMainViewModel(new AdminViewModelOptions
            {
                RegistryStore = new ServerRegistryStore(registryPath),
                TokenStore = tokens,
                AdminVersion = AppInfo.Current.VersionString,
                ClientFactory = async profile =>
                {
                    var token = await tokens.GetAsync(profile.Id);
                    if (string.IsNullOrWhiteSpace(profile.ControlUrl))
                        throw new AdminControlException("не задан Control URL для " + profile.Name);
                    if (string.IsNullOrWhiteSpace(token))
                        throw new AdminControlException("не задан токен админа для " + profile.Name);
                    return new AdminApiClient(PinnedHttp.CreateClient(profile.TlsPin, TimeSpan.FromSeconds(25)), profile.ControlUrl, token);
                },
                ConfirmAsync = async message => await MainThread.InvokeOnMainThreadAsync(
                    () => DisplayAlert("КИБЕРКИТ АДМИН", message, "Продолжить", "Отмена")),
            });
            BindingContext = _vm;
            _vm.PropertyChanged += Vm_PropertyChanged;
            VersionLabel.Text = "v" + AppInfo.Current.VersionString;
            await _vm.InitializeAsync();
        }
        catch (Exception ex)
        {
            StatusLine.Text = "error: " + ex.Message;
        }
    }

    private void Vm_PropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName != nameof(AdminMainViewModel.JoinQrPng)) return;
        MainThread.BeginInvokeOnMainThread(() =>
        {
            var png = _vm?.JoinQrPng;
            QrImage.Source = png is { Length: > 0 }
                ? ImageSource.FromStream(() => new MemoryStream(png))
                : null;
        });
    }

    private async void CopyJoinUrl_Click(object? sender, EventArgs e)
    {
        if (_vm is null || string.IsNullOrWhiteSpace(_vm.JoinUrl)) return;
        await Clipboard.Default.SetTextAsync(_vm.JoinUrl);
        _vm.StatusLine = "QR-ссылка скопирована";
    }

    private async void CopyJoinLink_Click(object? sender, EventArgs e)
    {
        if (_vm is null || string.IsNullOrWhiteSpace(_vm.JoinWindowsLink)) return;
        await Clipboard.Default.SetTextAsync(_vm.JoinWindowsLink);
        _vm.StatusLine = "ссылка kiberkit://enroll скопирована";
    }
}
