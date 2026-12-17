using Kiberkit.Android.Maui.ViewModels;

namespace Kiberkit.Android.Maui;

public partial class MainPage : ContentPage
{
    private readonly ClientMainViewModel _viewModel;

    public MainPage()
    {
        InitializeComponent();
        _viewModel = new ClientMainViewModel(new AndroidClientPlatform());
        BindingContext = _viewModel;
        Loaded += OnLoaded;
        MainActivity.PendingJoinReady = () =>
            MainThread.BeginInvokeOnMainThread(async () => await _viewModel.ProcessPendingJoinAsync());
    }

    private async void OnLoaded(object? sender, EventArgs e)
    {
        await _viewModel.OnLoadedAsync();
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        _viewModel.OnAppearing();
    }

    protected override void OnDisappearing()
    {
        _viewModel.OnDisappearing();
        base.OnDisappearing();
    }
}
