param([switch]$SelfTest)
$ErrorActionPreference='Stop'
try {
    Add-Type -AssemblyName System.Windows.Forms,System.Drawing
    $source=Join-Path $PSScriptRoot 'Launcher.cs'
    Add-Type -TypeDefinition ([IO.File]::ReadAllText($source,[Text.Encoding]::UTF8)) -ReferencedAssemblies @('System.dll','System.Core.dll','System.Windows.Forms.dll','System.Drawing.dll')
    [UminekoArabicLauncher.Entry]::Run($PSScriptRoot,[bool]$SelfTest)
} catch {
    if ($SelfTest) { throw }
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show("Could not start the launcher. Extract the complete package and try again.`n`n$($_.Exception.Message)",'Umineko Arabic Answers')
    exit 1
}
