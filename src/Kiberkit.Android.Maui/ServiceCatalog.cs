namespace Kiberkit.Android.Maui;

/// <summary>
/// Known services whose traffic is routed through the VPS. On the first run
/// (no saved allowlist yet) the app pre-checks those of them that are installed.
/// Android cannot map domains to apps automatically, so the list is curated.
/// </summary>
public static class ServiceCatalog
{
    /// <summary>Google Play packages required for downloading/updating apps.</summary>
    public static readonly string[] GooglePlayDefaults =
    [
        "com.android.vending",
        "com.google.android.gms",
        "com.google.android.gsf",
    ];

    public static readonly (string Service, string Package)[] Apps =
    [
        ("Google Play", "com.android.vending"),
        ("Google Play Services", "com.google.android.gms"),
        ("Google Services", "com.google.android.gsf"),
        ("ChatGPT", "com.openai.chatgpt"),
        ("Gemini", "com.google.android.apps.bard"),
        ("Claude", "com.anthropic.claude"),
        ("Perplexity", "ai.perplexity.app.android"),
        ("DeepSeek", "com.deepseek.chat"),
        ("Grok", "ai.x.grok"),
        ("X", "com.twitter.android"),
        ("YouTube", "com.google.android.youtube"),
        ("YouTube Music", "com.google.android.apps.youtube.music"),
        ("Telegram", "org.telegram.messenger"),
        ("Telegram X", "org.thunderdog.challegram"),
        ("Discord", "com.discord"),
        ("TikTok", "com.zhiliaoapp.musically"),
        ("TikTok (trill)", "com.ss.android.ugc.trill"),
        ("Netflix", "com.netflix.mediaclient"),
        ("Instagram", "com.instagram.android"),
        ("Facebook", "com.facebook.katana"),
        ("WhatsApp", "com.whatsapp"),
        ("Messenger", "com.facebook.orca"),
        ("Proton Mail", "ch.protonmail.android"),
        ("Proton VPN", "ch.protonvpn.android"),
        ("Tuta", "com.tutao.tutanota"),
        ("Speedtest", "org.ookla.speedtest"),
        ("Spotify", "com.spotify.music"),
        ("Twitch", "tv.twitch.android.app"),
        ("Reddit", "com.reddit.frontpage"),
        ("LinkedIn", "com.linkedin.android"),
        ("Zoom", "us.zoom.videomeetings"),
        ("Duolingo", "com.duolingo"),
        ("PayPal", "com.paypal.android.p2pmobile"),
        ("Epic Games", "com.epicgames.portal"),
        ("Roblox", "com.roblox.client"),
        ("Google", "com.google.android.googlequicksearchbox"),
        ("Chrome", "com.android.chrome"),
        ("Firefox", "org.mozilla.firefox"),
    ];

    /// <summary>Packages that must never be checked by default (still selectable manually).</summary>
    private static readonly string[] NeverDefault = ["com.yandex.browser"];

    public static string[] DefaultPackages { get; } = Apps
        .Select(app => app.Package)
        .Except(NeverDefault, StringComparer.Ordinal)
        .Distinct(StringComparer.Ordinal)
        .ToArray();
}
