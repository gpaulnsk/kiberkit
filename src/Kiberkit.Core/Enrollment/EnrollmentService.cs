using Kiberkit.Core.Profiles;
using Kiberkit.Core.Runtime;

namespace Kiberkit.Core.Enrollment;

public sealed record EnrollmentPollResult(string Status, bool Installed, ProfileInstallResult? Install);

/// <summary>
/// Orchestrates the enrollment flow the PowerShell client performs:
/// request → save pending state → poll → install the issued profile.
/// </summary>
public sealed class EnrollmentService
{
    private readonly EnrollmentClient _client;
    private readonly EnrollmentStateStore _stateStore;
    private readonly ProfileInstaller _installer;

    public EnrollmentService(EnrollmentClient client, EnrollmentStateStore stateStore, ProfileInstaller installer)
    {
        _client = client ?? throw new ArgumentNullException(nameof(client));
        _stateStore = stateStore ?? throw new ArgumentNullException(nameof(stateStore));
        _installer = installer ?? throw new ArgumentNullException(nameof(installer));
    }

    public async Task<EnrollmentState> StartAsync(
        string name,
        string machineId,
        string publicKey,
        string? os = null,
        string? clientVersion = null,
        CancellationToken ct = default)
    {
        var response = await _client.RequestAsync(new EnrollmentRequest
        {
            Name = name,
            MachineId = machineId,
            PublicKey = publicKey,
            Os = os,
            ClientVersion = clientVersion,
        }, ct).ConfigureAwait(false);

        var state = new EnrollmentState
        {
            RequestId = response.RequestId,
            PendingToken = response.PendingToken,
            Name = name,
            Status = string.IsNullOrWhiteSpace(response.Status) ? "pending" : response.Status,
            Created = DateTimeOffset.Now.ToString("o"),
        };
        _stateStore.Save(state);
        return state;
    }

    public async Task<EnrollmentPollResult> PollAsync(CancellationToken ct = default)
    {
        var state = _stateStore.Load() ?? throw new InvalidOperationException("no pending enrollment state");
        var status = await _client.GetStatusAsync(state, ct).ConfigureAwait(false);

        if (!status.IsApproved)
        {
            state.Status = status.Status;
            _stateStore.Save(state);
            return new EnrollmentPollResult(status.Status, false, null);
        }

        var controlUrl = ClientControlUrl.Normalize(status.ControlUrl) ?? _client.BaseUri.AbsoluteUri;
        var pin = CertPin.Normalize(status.CertPin) ?? string.Empty;
        var install = _installer.Install(state.Name, status.Profile!, status.DeviceToken, controlUrl: controlUrl, certPin: pin);
        new ClientServerSettingsStore(_installer.Root).Save(controlUrl, pin);
        state.Status = "approved";
        _stateStore.Save(state);
        return new EnrollmentPollResult("approved", true, install);
    }
}
