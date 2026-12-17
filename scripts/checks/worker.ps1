# Keep the protocol streams separate from each hook's console.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$reader = [Console]::In
$writer = [Console]::Out
$errors = [Console]::Error
while ($null -ne ($line = $reader.ReadLine())) {
  $request = ConvertFrom-Json -InputObject $line
  $saved = @{}
  $stdout = [IO.StringWriter]::new()
  $stderr = [IO.StringWriter]::new()
  $code = 0
  Push-Location -LiteralPath $request.cwd
  try {
    foreach ($field in $request.env.PSObject.Properties) {
      $saved[$field.Name] = [Environment]::GetEnvironmentVariable($field.Name)
      [Environment]::SetEnvironmentVariable($field.Name, $field.Value)
    }
    [Console]::SetIn([IO.StringReader]::new($request.payload))
    [Console]::SetOut($stdout)
    [Console]::SetError($stderr)
    $arguments = $request.arguments
    $global:LASTEXITCODE = 0
    & $request.path @arguments | ForEach-Object { $stdout.WriteLine($_) }
    $code = $LASTEXITCODE
  } catch {
    $code = 1
    $stderr.WriteLine($_.ToString())
  } finally {
    if ($request.env.TEST_LONG_COMMAND) {
      Remove-TypeData -TypeName System.Windows.Forms.Form -ErrorAction SilentlyContinue
    }
    [Console]::SetIn($reader)
    [Console]::SetOut($writer)
    [Console]::SetError($errors)
    foreach ($key in $saved.Keys) {
      [Environment]::SetEnvironmentVariable($key, $saved[$key])
    }
    Pop-Location
  }
  $writer.WriteLine((ConvertTo-Json -Compress -InputObject @{
    code = $code
    out = $stdout.ToString().Replace([Environment]::NewLine, [string][char]10)
    err = $stderr.ToString()
  }))
}
