using System.Text.Json;
using System.Text.Json.Serialization;

namespace Kiberkit.Core.Json;

/// <summary>Shared JSON policy: camelCase, case-insensitive reads, no nulls on write.</summary>
public static class KkJson
{
    public static readonly JsonSerializerOptions Options = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
        WriteIndented = false,
    };

    public static readonly JsonSerializerOptions Indented = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
        WriteIndented = true,
    };
}
