using Kiberkit.Core.Admin;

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
                    return new AdminApiClient(new HttpClient { Timeout = TimeSpan.FromSeconds(25) }, profile.ControlUrl, token);
                },
                ConfirmAsync = async message => await MainThread.InvokeOnMainThreadAsync(
                    () => DisplayAlert("КИБЕРКИТ АДМИН", message, "Продолжить", "Отмена")),
            });
            BindingContext = _vm;
            VersionLabel.Text = "v" + AppInfo.Current.VersionString;
            await _vm.InitializeAsync();
        }
        catch (Exception ex)
        {
            StatusLine.Text = "error: " + ex.Message;
        }
    }
}
