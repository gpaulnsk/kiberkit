using System.IO.Compression;

namespace Kiberkit.Core.Update;

public sealed record UpdateApplyResult(string Version, string BackupDirectory, int FilesCopied);

/// <summary>
/// Applies an update zip over the program directory: keeps configs, data,
/// logs, backups, settings and the core binary; backs up replaced files and
/// rolls back on failure.
/// </summary>
public sealed class UpdateApplier
{
    private static readonly HashSet<string> Protected = new(StringComparer.OrdinalIgnoreCase)
    {
        "configs", "data", "logs", "backups", "settings.json", "core",
    };

    public UpdateApplyResult Apply(string zipPath, string targetDir, string marker = "Kiberkit.Windows.Wpf.exe")
    {
        if (!File.Exists(zipPath)) throw new UpdateException("update package not found: " + zipPath);
        if (!Directory.Exists(targetDir)) throw new UpdateException("target directory not found: " + targetDir);

        var temp = Path.Combine(Path.GetTempPath(), "kk-update-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temp);
        try
        {
            var extracted = Path.Combine(temp, "x");
            ZipFile.ExtractToDirectory(zipPath, extracted);
            var root = FindPackageRoot(extracted, marker);

            var version = ReadVersion(root);
            var stamp = DateTime.Now.ToString("yyyyMMdd-HHmmss");
            var backup = Path.Combine(targetDir, "backups", $"update-{stamp}");
            Directory.CreateDirectory(backup);

            var copied = 0;
            var created = new List<string>();
            var backedUp = new List<string>();

            try
            {
                foreach (var file in Directory.EnumerateFiles(root, "*", SearchOption.AllDirectories))
                {
                    var relative = Path.GetRelativePath(root, file);
                    if (IsProtected(relative)) continue;

                    var destination = Path.Combine(targetDir, relative);
                    var parent = Path.GetDirectoryName(destination);
                    if (!string.IsNullOrEmpty(parent)) Directory.CreateDirectory(parent);

                    if (File.Exists(destination))
                    {
                        var backupPath = Path.Combine(backup, relative);
                        var backupParent = Path.GetDirectoryName(backupPath);
                        if (!string.IsNullOrEmpty(backupParent)) Directory.CreateDirectory(backupParent);
                        File.Copy(destination, backupPath, overwrite: true);
                        backedUp.Add(relative);
                    }
                    else
                    {
                        created.Add(relative);
                    }

                    File.Copy(file, destination, overwrite: true);
                    copied++;
                }

                if (!File.Exists(Path.Combine(targetDir, marker)))
                    throw new UpdateException("package has no " + marker);

                return new UpdateApplyResult(version, backup, copied);
            }
            catch
            {
                foreach (var relative in created)
                {
                    try { File.Delete(Path.Combine(targetDir, relative)); } catch (IOException) { }
                }
                foreach (var relative in backedUp)
                {
                    try
                    {
                        var source = Path.Combine(backup, relative);
                        var destination = Path.Combine(targetDir, relative);
                        if (File.Exists(source)) File.Copy(source, destination, overwrite: true);
                    }
                    catch (IOException)
                    {
                    }
                }
                throw;
            }
        }
        finally
        {
            try { Directory.Delete(temp, recursive: true); } catch (IOException) { }
        }
    }

    private static string FindPackageRoot(string extracted, string marker)
    {
        if (File.Exists(Path.Combine(extracted, marker))) return extracted;

        var directories = Directory.GetDirectories(extracted);
        if (directories.Length == 1 && File.Exists(Path.Combine(directories[0], marker))) return directories[0];

        throw new UpdateException("package has no " + marker);
    }

    private static bool IsProtected(string relative)
    {
        var first = relative.Split(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar)[0];
        return Protected.Contains(first);
    }

    private static string ReadVersion(string root)
    {
        var path = Path.Combine(root, "VERSION");
        if (!File.Exists(path)) return "unknown";
        return File.ReadLines(path).FirstOrDefault()?.Trim() ?? "unknown";
    }
}
