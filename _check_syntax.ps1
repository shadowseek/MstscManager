$e = $null
$t = $null
$path = "E:\UEFun\MstscManager\Server\setup.ps1"
[void][System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$t, [ref]$e)
Write-Host "Parse errors: $($e.Count)"
foreach ($err in $e) {
    Write-Host "  Line $($err.Extent.StartLineNumber): $($err.Message)"
}
Remove-Item $MyInvocation.MyCommand.Path -Force
