using Kiberkit.Core.Mvvm;

namespace Kiberkit.Android.Maui.ViewModels;

public sealed class AppItemViewModel : ObservableObject
{
    private readonly Action<AppItemViewModel, bool>? _includedChanged;
    private bool _included;

    public AppItemViewModel(string package, string label, bool included, Action<AppItemViewModel, bool>? includedChanged = null)
    {
        Package = package;
        Label = label;
        _included = included;
        _includedChanged = includedChanged;
    }

    public string Package { get; }
    public string Label { get; }

    public bool Included
    {
        get => _included;
        set
        {
            if (!SetProperty(ref _included, value)) return;
            _includedChanged?.Invoke(this, value);
        }
    }
}
