using Microsoft.Maui.ApplicationModel;
using Microsoft.Maui.Controls;
using Microsoft.Maui.Graphics;
using ZXing.Net.Maui;
using ZXing.Net.Maui.Controls;

namespace Kiberkit.Android.Maui;

public sealed class QrScanPage : ContentPage
{
    private readonly TaskCompletionSource<string?> _result = new(TaskCreationOptions.RunContinuationsAsynchronously);
    private readonly CameraBarcodeReaderView _view;
    private int _closed;

    public Task<string?> Result => _result.Task;

    public QrScanPage()
    {
        BackgroundColor = Color.FromArgb("#201D1D");
        Title = "QR-код сервера";

        _view = new CameraBarcodeReaderView
        {
            Options = new BarcodeReaderOptions
            {
                Formats = BarcodeFormats.TwoDimensional,
                AutoRotate = true,
                Multiple = false,
                TryHarder = true,
            },
            HorizontalOptions = LayoutOptions.Fill,
            VerticalOptions = LayoutOptions.Fill,
        };
        _view.BarcodesDetected += OnDetected;

        var hint = new Label
        {
            Text = "НАВЕДИТЕ КАМЕРУ НА QR-КОД СЕРВЕРА",
            TextColor = Colors.White,
            FontSize = 13,
            FontAttributes = FontAttributes.Bold,
            HorizontalTextAlignment = TextAlignment.Center,
            BackgroundColor = Color.FromArgb("#B0201D1D"),
            Padding = new Thickness(10, 8),
            Margin = new Thickness(12, 18, 12, 0),
            VerticalOptions = LayoutOptions.Start,
        };
        var cancel = new Button
        {
            Text = "ОТМЕНА",
            BackgroundColor = Color.FromArgb("#302C2C"),
            TextColor = Colors.White,
            FontAttributes = FontAttributes.Bold,
            CornerRadius = 4,
            HeightRequest = 46,
            Margin = new Thickness(24, 0, 24, 28),
            VerticalOptions = LayoutOptions.End,
        };
        cancel.Clicked += (_, _) => Close(null);

        Content = new Grid
        {
            Children = { _view, hint, cancel },
        };
    }

    private void OnDetected(object? sender, BarcodeDetectionEventArgs e)
    {
        var value = e.Results?.FirstOrDefault()?.Value;
        if (!string.IsNullOrWhiteSpace(value)) Close(value);
    }

    private void Close(string? value)
    {
        if (Interlocked.Exchange(ref _closed, 1) != 0) return;
        MainThread.BeginInvokeOnMainThread(() =>
        {
            try { _view.IsDetecting = false; } catch (Exception) { }
            _result.TrySetResult(value);
        });
    }
}
