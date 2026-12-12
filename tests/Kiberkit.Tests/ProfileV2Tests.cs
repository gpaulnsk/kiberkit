using Kiberkit.Core.Enrollment;
using Kiberkit.Core.Profiles;

namespace Kiberkit.Tests;

public sealed class ProfileV2Tests
{
    [Fact]
    public void FindPlaceholders_returns_distinct_tokens()
    {
        const string yaml = "a: __KK_LOCAL_KEY__\nb: __KK_WG_IP__\nc: __KK_LOCAL_KEY__\n";

        var placeholders = ProfileV2.FindPlaceholders(yaml);

        Assert.Equal(["__KK_LOCAL_KEY__", "__KK_WG_IP__"], placeholders);
        Assert.True(ProfileV2.HasUnresolvedPlaceholders(yaml));
    }

    [Fact]
    public void ReplaceLocalKey_replaces_every_occurrence_and_leaves_others()
    {
        const string yaml = "private-key: __KK_LOCAL_KEY__\nbackup: __KK_LOCAL_KEY__\nip: __KK_WG_IP__\n";

        var result = ProfileV2.ReplaceLocalKey(yaml, "KEYKEYKEY=");

        Assert.DoesNotContain(ProfileV2.LocalKeyPlaceholder, result);
        Assert.Equal(2, result.Split("KEYKEYKEY=").Length - 1);
        Assert.Equal(["__KK_WG_IP__"], ProfileV2.FindPlaceholders(result));
    }

    [Fact]
    public void ReplaceLocalKey_requires_placeholder()
    {
        Assert.Throws<InvalidOperationException>(() => ProfileV2.ReplaceLocalKey("proxies: []\n", "KEY="));
    }

    [Fact]
    public void ReplaceLocalKey_rejects_multiline_key()
    {
        Assert.Throws<ArgumentException>(() => ProfileV2.ReplaceLocalKey("private-key: __KK_LOCAL_KEY__\n", "KEY=\nMORE"));
    }

    [Fact]
    public void ParseMetadata_accepts_schema_v2()
    {
        const string json = """
            {"schema":2,"requires_local_key":true,"private_key_placeholder":"__KK_LOCAL_KEY__","server_id":"vps-example","profile_version":"2026.12.1","public_key":"PUB"}
            """;

        var metadata = ProfileV2.ParseMetadata(json);

        Assert.Equal(2, metadata.Schema);
        Assert.True(metadata.RequiresLocalKey);
        Assert.Equal("vps-example", metadata.ServerId);
        Assert.Equal("2026.12.1", metadata.ProfileVersion);
    }

    [Fact]
    public void ParseMetadata_rejects_wrong_schema()
    {
        const string json = """{"schema":1,"requires_local_key":true,"private_key_placeholder":"__KK_LOCAL_KEY__"}""";

        Assert.Throws<FormatException>(() => ProfileV2.ParseMetadata(json));
    }

    [Fact]
    public void ParseMetadata_rejects_wrong_placeholder()
    {
        const string json = """{"schema":2,"requires_local_key":true,"private_key_placeholder":"__OTHER__"}""";

        Assert.Throws<FormatException>(() => ProfileV2.ParseMetadata(json));
    }

    [Fact]
    public void StateStore_roundtrip_and_clear()
    {
        var dir = Path.Combine(Path.GetTempPath(), "kk-enroll-" + Guid.NewGuid().ToString("N"));
        var path = Path.Combine(dir, "data", "enrollment.json");
        try
        {
            var store = new EnrollmentStateStore(path);
            Assert.Null(store.Load());

            store.Save(new EnrollmentState
            {
                RequestId = "req_abc",
                PendingToken = "ptok",
                Name = "client7",
                Status = "pending",
                Created = "2026-12-12T09:00:00Z",
            });

            var loaded = store.Load();
            Assert.NotNull(loaded);
            Assert.Equal("req_abc", loaded!.RequestId);
            Assert.Equal("ptok", loaded.PendingToken);
            Assert.Equal("client7", loaded.Name);

            store.Clear();
            Assert.False(File.Exists(path));
        }
        finally
        {
            if (Directory.Exists(dir)) Directory.Delete(dir, recursive: true);
        }
    }
}
