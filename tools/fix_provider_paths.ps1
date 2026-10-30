# Sync rule-provider file paths in runtime config.yaml to md5(url) (app computes path this way).
#
# BUGFIX 16.10: the MatchEvaluator scriptblock used to contain Write-Output on line ~16.
#   ALL pipeline output of a delegate becomes the regex replacement result, so the status
#   lines "path fixed: NAME -> MD5" were PASTED INTO config.yaml and swallowed provider
#   blocks (18 corrupted lines found 14.10; repaired by fix_config2.py). Status messages
#   are now collected in $fixed and printed AFTER the Replace.
#
# NOTE 16.10: %APPDATA%\KiberportalX\config.yaml is a VIEW file (the GUI rewrites it on
#   start; the core reads its own config under systemprofile\... which is access-denied).
#   Editing paths there is informational only - do not expect routing changes from it.
$cfg = "$env:APPDATA\KiberportalX\config.yaml"
$text = [IO.File]::ReadAllText($cfg)
$orig = $text
$md5 = [System.Security.Cryptography.MD5]::Create()
function MD5Hex($s) { ($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($s)) | ForEach-Object { $_.ToString('x2') }) -join '' }

# For each provider block: capture name, url, path; set path = md5(url)
$fixed = New-Object System.Collections.Generic.List[string]
$pattern = '(?ms)^  (?<name>\S+):\r?\n(?:    [^\r\n]*\r?\n)*?    path: "(?<path>[^"]+)"\r?\n    type: http\r?\n    url: (?<url>\S+)'
$m2 = [regex]::Replace($text, $pattern, {
  param($m)
  $url = $m.Groups['url'].Value
  $want = "C:\\Users\\Paul2\\AppData\\Roaming\\KiberportalX\\profiles\\providers\\1791922948349\\rules\\" + (MD5Hex $url)
  $cur = $m.Groups['path'].Value
  if ($cur -eq $want) { return $m.Value }
  $null = $fixed.Add($m.Groups['name'].Value)
  return $m.Value.Replace('path: "' + $cur + '"', 'path: "' + $want + '"')
}.GetNewClosure())

if ($m2 -ne $orig) {
  [IO.File]::WriteAllText($cfg, $m2, (New-Object System.Text.UTF8Encoding($false)))
  Write-Output ("path fixed ({0}): {1}" -f $fixed.Count, ($fixed -join ', '))
  Write-Output "config.yaml SAVED"
} else {
  Write-Output "no path changes"
}
