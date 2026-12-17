using System.ComponentModel;
using System.Reflection;
using System.Windows;
using System.Windows.Threading;
using Kiberkit.Windows.Wpf.ViewModels;
using Drawing = System.Drawing;
using WinForms = System.Windows.Forms;

namespace Kiberkit.Windows.Wpf;

public partial class MainWindow : Window
{
    private const string ExitEventName = "Kiberkit.Exit";

    private readonly ClientMainViewModel _vm;
    private readonly DispatcherTimer _timer;
    private WinForms.NotifyIcon? _tray;
    private bool _exiting;

    private static readonly MethodInfo? ShowTrayMenu =
        typeof(WinForms.NotifyIcon).GetMethod("ShowContextMenu",
            BindingFlags.Instance | BindingFlags.NonPublic);

    public MainWindow()
    {
        InitializeComponent();

        _vm = new ClientMainViewModel();
        DataContext = _vm;
        _vm.PropertyChanged += OnViewModelPropertyChanged;
        _vm.ExitRequested += OnExitRequested;

        _timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(3) };
        _timer.Tick += async (_, _) =>
        {
            if (_exiting) return;
            await _vm.TickAsync();
        };
        _timer.Start();

        InitializeTray();
        StartExitListener();
        StartJoinListener();

        Loaded += async (_, _) => await _vm.InitializeAsync();
        Closing += (_, args) =>
        {
            if (_exiting) return;
            args.Cancel = true;
            Hide();
        };
        Closed += (_, _) =>
        {
            _timer.Stop();
            _tray?.Dispose();
            _vm.PropertyChanged -= OnViewModelPropertyChanged;
            _vm.ExitRequested -= OnExitRequested;
            _vm.Dispose();
        };
    }

    private void OnViewModelPropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (_tray is null) return;
        if (e.PropertyName == nameof(ClientMainViewModel.TrayText) || e.PropertyName is null)
            _tray.Text = _vm.TrayText;
    }

    private void OnExitRequested(object? sender, EventArgs e)
    {
        _exiting = true;
        if (_tray is not null) _tray.Visible = false;
        Close();
    }

    private void InitializeTray()
    {
        _tray = new WinForms.NotifyIcon
        {
            Icon = LoadTrayIcon(),
            Text = _vm.TrayText,
            Visible = true,
        };

        var menu = new WinForms.ContextMenuStrip();
        menu.Items.Add("Открыть", null, (_, _) => RestoreWindow());
        menu.Items.Add("Подключить", null, (_, _) =>
        {
            if (_vm.ConnectCommand.CanExecute(null)) _vm.ConnectCommand.Execute(null);
        });
        menu.Items.Add("Отключить", null, (_, _) => _vm.Disconnect());
        menu.Items.Add(new WinForms.ToolStripSeparator());
        menu.Items.Add("Выход", null, (_, _) =>
        {
            _exiting = true;
            _vm.Disconnect();
            if (_tray is not null) _tray.Visible = false;
            Close();
        });

        _tray.ContextMenuStrip = menu;
        _tray.MouseClick += (_, e) =>
        {
            // Right click opens the menu natively. A single left click must use the
            // same internal path, otherwise the menu is mispositioned and stays open.
            if (e.Button != WinForms.MouseButtons.Left) return;
            if (ShowTrayMenu is not null) ShowTrayMenu.Invoke(_tray, null);
            else menu.Show(WinForms.Cursor.Position);
        };
    }

    private void StartExitListener()
    {
        var thread = new Thread(() =>
        {
            try
            {
                using var signal = new EventWaitHandle(false, EventResetMode.AutoReset, ExitEventName);
                signal.WaitOne();
                Dispatcher.BeginInvoke(() =>
                {
                    _exiting = true;
                    _vm.Disconnect();
                    Close();
                });
            }
            catch (Exception)
            {
            }
        })
        {
            IsBackground = true,
        };
        thread.Start();
    }

    private void StartJoinListener()
    {
        var thread = new Thread(() =>
        {
            try
            {
                using var signal = new EventWaitHandle(false, EventResetMode.AutoReset, "Kiberkit.Join");
                while (true)
                {
                    signal.WaitOne();
                    Dispatcher.BeginInvoke(async () =>
                    {
                        await _vm.ProcessPendingJoinAsync();
                        RestoreWindow();
                    });
                }
            }
            catch (Exception)
            {
            }
        })
        {
            IsBackground = true,
        };
        thread.Start();
    }

    private static Drawing.Icon LoadTrayIcon()
    {
        try
        {
            var path = Environment.ProcessPath;
            if (!string.IsNullOrEmpty(path))
            {
                var icon = Drawing.Icon.ExtractAssociatedIcon(path);
                if (icon is not null) return icon;
            }
        }
        catch (Exception)
        {
        }

        return Drawing.SystemIcons.Application;
    }

    private void RestoreWindow()
    {
        Show();
        WindowState = WindowState.Normal;
        Activate();
    }
}
