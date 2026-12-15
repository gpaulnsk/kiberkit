using System.Text.Json;
using Kiberkit.Core.Admin;

namespace Kiberkit.Admin.Android;

public partial class MainPage : ContentPage
{
    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(25) };
    private AdminApiClient? _api;
    private bool _initialized;
    private bool _busy;

    public MainPage()
    {
        InitializeComponent();
    }

    protected override async void OnAppearing()
    {
        base.OnAppearing();
        if (_initialized) return;
        _initialized = true;
        VersionLabel.Text = "v" + AppInfo.Current.VersionString;
        var server = AdminSession.ServerUrl;
        ServerEntry.Text = server;
        TokenEntry.Text = await AdminSession.LoadTokenAsync();
        if (string.IsNullOrWhiteSpace(TokenEntry.Text))
        {
            ConnectionCard.IsVisible = true;
            ConnectionStatus.Text = "введите токен админа";
            StatusLine.Text = "нет токена";
            return;
        }
        try
        {
            _api = new AdminApiClient(_http, server, TokenEntry.Text.Trim());
        }
        catch (Exception ex)
        {
            ConnectionCard.IsVisible = true;
            ConnectionStatus.Text = ex.Message;
            return;
        }
        ConnectionCard.IsVisible = false;
        await RefreshAsync();
    }

    private void Settings_Clicked(object? sender, EventArgs e)
    {
        ConnectionCard.IsVisible = !ConnectionCard.IsVisible;
        if (ConnectionCard.IsVisible) ConnectionStatus.Text = "изменение подключения";
    }

    private async void Save_Clicked(object? sender, EventArgs e)
    {
        var server = (ServerEntry.Text ?? string.Empty).Trim();
        var token = (TokenEntry.Text ?? string.Empty).Trim();
        if (string.IsNullOrWhiteSpace(server) || string.IsNullOrWhiteSpace(token))
        {
            ConnectionStatus.Text = "нужны сервер и токен";
            return;
        }
        AdminApiClient api;
        try
        {
            api = new AdminApiClient(_http, server, token);
        }
        catch (Exception ex)
        {
            ConnectionStatus.Text = ex.Message;
            return;
        }
        SaveButton.IsEnabled = false;
        ConnectionStatus.Text = "проверка...";
        try
        {
            var status = await api.GetStatusAsync();
            await AdminSession.SaveAsync(server, token);
            _api = api;
            ConnectionStatus.Text = "подключено: " + status.Hostname;
            ConnectionCard.IsVisible = false;
            await RefreshAsync();
        }
        catch (Exception ex)
        {
            ConnectionStatus.Text = "ошибка: " + ex.Message;
        }
        finally
        {
            SaveButton.IsEnabled = true;
        }
    }

    private async void Refresh_Clicked(object? sender, EventArgs e) => await RefreshAsync();

    private async Task RefreshAsync()
    {
        if (_api is null)
        {
            StatusLine.Text = "нет подключения";
            return;
        }
        if (_busy) return;
        _busy = true;
        RefreshButton.IsEnabled = false;
        var errors = new List<string>();
        try
        {
            try
            {
                ApplyStatus(await _api.GetStatusAsync());
            }
            catch (Exception ex)
            {
                ServerStatus.Text = "сервер: ошибка — " + ex.Message;
                errors.Add("сервер: " + ex.Message);
            }
            try
            {
                RenderRequests(await _api.GetRequestsAsync());
            }
            catch (Exception ex)
            {
                errors.Add("заявки: " + ex.Message);
            }
            try
            {
                RenderClients(await _api.GetClientsAsync());
            }
            catch (Exception ex)
            {
                errors.Add("клиенты: " + ex.Message);
            }
            try
            {
                RenderReports(await _api.GetReportsAsync());
            }
            catch (Exception ex)
            {
                errors.Add("отчёты: " + ex.Message);
            }
            StatusLine.Text = errors.Count == 0
                ? "обновлено " + DateTime.Now.ToString("HH:mm:ss")
                : "ошибка: " + string.Join(" · ", errors);
        }
        finally
        {
            _busy = false;
            RefreshButton.IsEnabled = true;
        }
    }

    private void ApplyStatus(AdminServerStatus status)
    {
        ServerStatus.Text = string.IsNullOrWhiteSpace(status.Hostname) ? "сервер доступен" : "сервер доступен · " + status.Hostname;
        ServerStatus.TextColor = Color.FromArgb("#30D158");
        AutoApproveLabel.Text = status.AutoApprove
            ? "Автоодобрение заявок: ВКЛ до " + status.AutoApproveUntil
            : "Автоодобрение заявок: выкл";
        AutoApproveLabel.TextColor = status.AutoApprove ? Color.FromArgb("#FF9F0A") : Color.FromArgb("#9A9898");
        ServerInfo.Text = $"{status.Container}\npeers: {status.Peers}\n{status.Awg}\n{status.Go}";
    }

    private void RenderRequests(IReadOnlyList<AdminRequestItem> items)
    {
        RequestsList.Children.Clear();
        var pending = items.Count(r => r.Status == "pending");
        RequestsCount.Text = $"{items.Count} · ожидают {pending}";
        foreach (var item in items.Take(30))
        {
            var stack = new VerticalStackLayout { Spacing = 4 };
            stack.Add(new Label
            {
                Text = $"{item.Name} · {StatusText(item.Status)}",
                FontAttributes = FontAttributes.Bold,
                FontSize = 14,
                TextColor = item.Status == "pending" ? Color.FromArgb("#FF9F0A") : Color.FromArgb("#FDFCFC"),
            });
            var details = $"{item.Id} · слот {(item.Slot?.ToString() ?? "-")}";
            if (!string.IsNullOrWhiteSpace(item.Ip)) details += " · " + item.Ip;
            if (!string.IsNullOrWhiteSpace(item.Created)) details += "\n" + item.Created;
            stack.Add(new Label { Text = details, Style = FindStyle("KkCaption") });
            if (item.Status == "pending")
            {
                var row = new HorizontalStackLayout { Spacing = 8 };
                var id = item.Id;
                var approve = new Button { Text = "ОДОБРИТЬ", Style = FindStyle("KkPrimary") };
                approve.Clicked += async (_, _) => await RunActionAsync(async () =>
                {
                    var result = await _api!.ApproveAsync(id);
                    return result.Slot is int slot ? $"одобрено: слот {slot}" : "одобрено";
                });
                var reject = new Button { Text = "ОТКЛОНИТЬ", Style = FindStyle("KkSecondary") };
                reject.Clicked += async (_, _) => await RunActionAsync(async () =>
                {
                    await _api!.RejectAsync(id);
                    return "отклонено";
                });
                row.Add(approve);
                row.Add(reject);
                stack.Add(row);
            }
            RequestsList.Children.Add(new Border { Style = FindStyle("KkRow"), Content = stack });
        }
        if (items.Count == 0) RequestsList.Children.Add(new Label { Text = "заявок нет", Style = FindStyle("KkCaption") });
    }

    private void RenderClients(IReadOnlyList<AdminClientItem> items)
    {
        ClientsList.Children.Clear();
        ClientsCount.Text = items.Count.ToString();
        foreach (var item in items.Take(40))
        {
            var stack = new VerticalStackLayout { Spacing = 4 };
            stack.Add(new Label
            {
                Text = $"#{item.Slot} {item.Name} · {StatusText(item.Status)}",
                FontAttributes = FontAttributes.Bold,
                FontSize = 14,
            });
            var details = $"{item.Ip}" + (string.IsNullOrWhiteSpace(item.LastSeen) ? string.Empty : " · был " + item.LastSeen);
            stack.Add(new Label { Text = details, Style = FindStyle("KkCaption") });
            if (item.Status == "active")
            {
                var id = item.Id;
                var revoke = new Button { Text = "ОТОЗВАТЬ", Style = FindStyle("KkDangerButton"), HorizontalOptions = LayoutOptions.Start };
                revoke.Clicked += async (_, _) => await RunActionAsync(async () =>
                {
                    await _api!.RevokeClientAsync(id);
                    return "клиент отозван";
                });
                stack.Add(revoke);
            }
            ClientsList.Children.Add(new Border { Style = FindStyle("KkRow"), Content = stack });
        }
        if (items.Count == 0) ClientsList.Children.Add(new Label { Text = "клиентов нет", Style = FindStyle("KkCaption") });
    }

    private void RenderReports(IReadOnlyList<AdminReportItem> items)
    {
        ReportsList.Children.Clear();
        ReportsCount.Text = items.Count.ToString();
        foreach (var item in items.Take(30))
        {
            var text = ReportText(item);
            ReportsList.Children.Add(new Border
            {
                Style = FindStyle("KkRow"),
                Content = new Label { Text = text, Style = FindStyle("KkCaption"), LineBreakMode = LineBreakMode.WordWrap },
            });
        }
        if (items.Count == 0) ReportsList.Children.Add(new Label { Text = "отчётов нет", Style = FindStyle("KkCaption") });
    }

    private async void Check_Clicked(object? sender, EventArgs e)
    {
        var url = (CheckUrlEntry.Text ?? string.Empty).Trim();
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            CheckStatus.Text = "нужен http(s) URL";
            return;
        }
        if (_api is null)
        {
            CheckStatus.Text = "нет подключения";
            return;
        }
        CheckButton.IsEnabled = false;
        CheckStatus.Text = "проверка...";
        try
        {
            var result = await _api.SendReportAsync(url);
            var text = result.Result ?? result.Route ?? "ok";
            if (!string.IsNullOrWhiteSpace(result.Rule)) text += " · " + result.Rule;
            CheckStatus.Text = text;
            StatusLine.Text = "проверка: " + (result.Route ?? "ok");
            await RefreshAsync();
        }
        catch (Exception ex)
        {
            CheckStatus.Text = "error: " + ex.Message;
        }
        finally
        {
            CheckButton.IsEnabled = true;
        }
    }

    private async Task RunActionAsync(Func<Task<string>> action)
    {
        if (_busy) return;
        _busy = true;
        RefreshButton.IsEnabled = false;
        try
        {
            var text = await action();
            StatusLine.Text = text;
            _busy = false;
            await RefreshAsync();
        }
        catch (Exception ex)
        {
            StatusLine.Text = "error: " + ex.Message;
        }
        finally
        {
            _busy = false;
            RefreshButton.IsEnabled = true;
        }
    }

    private static string StatusText(string status) => status switch
    {
        "pending" => "ожидает",
        "approved" => "одобрена",
        "rejected" => "отклонена",
        "revoked" => "отозвана",
        "active" => "активен",
        _ => status,
    };

    private static string ReportText(AdminReportItem item)
    {
        if (item.Payload is { ValueKind: JsonValueKind.Object } payload)
        {
            var kind = ReadString(payload, "kind") ?? "v2";
            var url = ReadString(payload, "url") ?? string.Empty;
            var result = string.Empty;
            if (payload.TryGetProperty("summary", out var summary) && summary.ValueKind == JsonValueKind.Object)
                result = ReadString(summary, "result") ?? string.Empty;
            if (result.Length == 0) result = ReadString(payload, "working_route") ?? string.Empty;
            var line = $"{kind} · {item.Created}\n{url}";
            if (result.Length > 0) line += "\n" + result;
            return line;
        }
        return item.Created ?? string.Empty;
    }

    private static string? ReadString(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : null;

    private static Style? FindStyle(string key) =>
        Application.Current?.Resources.TryGetValue(key, out var value) == true ? value as Style : null;
}
