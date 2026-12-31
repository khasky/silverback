function Confirm-Dialog([string]$Title, [string]$Text, [int]$Seconds) {
  Add-Type -AssemblyName System.Windows.Forms
  [System.Windows.Forms.Application]::EnableVisualStyles()
  $form = [System.Windows.Forms.Form]::new()
  $timer = [System.Windows.Forms.Timer]::new()
  try {
    $form.Text = $Title
    $form.ShowIcon = $false
    $form.StartPosition = 'CenterScreen'
    $form.TopMost = $true
    $height = if ($Text.Length -le 300 -and ($Text -split "`n").Length -le 8) { 235 } else { 450 }
    $form.ClientSize = [System.Drawing.Size]::new(680, $height)
    $form.MinimumSize = [System.Drawing.Size]::new(525, 250)
    $form.Padding = [System.Windows.Forms.Padding]::new(14, 14, 14, 0)
    $form.Font = [System.Drawing.Font]::new('Segoe UI', 10)
    $box = [System.Windows.Forms.TextBox]::new()
    $box.Multiline = $true
    $box.ReadOnly = $true
    $box.Font = [System.Drawing.Font]::new('Consolas', 11)
    $box.ScrollBars = 'Vertical'
    $box.Dock = 'Fill'
    $box.BackColor = [System.Drawing.Color]::White
    $Text = $Text -replace "\r\n?|\n", "`r`n"
    $box.Text = $Text
    if (![string]::Equals($box.Text, $Text, [StringComparison]::Ordinal)) { return $false }
    $form.Controls.Add($box)

    $buttons = [System.Windows.Forms.FlowLayoutPanel]::new()
    $buttons.Dock = 'Bottom'
    $buttons.FlowDirection = 'RightToLeft'
    $buttons.AutoSize = $true
    $buttons.Padding = [System.Windows.Forms.Padding]::new(0, 9, 0, 9)
    $form.Controls.Add($buttons)
    foreach ($label in 'No', 'Yes') {
      $button = [System.Windows.Forms.Button]::new()
      $button.Text = if (!$env:DROID_PLUGIN_ROOT) { $label } elseif ($label -eq 'Yes') { 'Allow once' } else { 'Deny' }
      $button.Size = [System.Drawing.Size]::new(122, 34)
      $button.DialogResult = $label
      $buttons.Controls.Add($button)
    }
    $form.CancelButton = $buttons.Controls[0]
    $form.ActiveControl = $form.CancelButton
    $countdown = [System.Windows.Forms.Label]::new()
    $countdown.AutoSize = $true
    $countdown.Margin = [System.Windows.Forms.Padding]::new(8, 10, 12, 0)
    $countdown.Text = "Automatic denial in $Seconds s"
    $buttons.Controls.Add($countdown)
    $timer.Interval = 200
    $timer.Add_Tick({
      $remaining = $Seconds - [Math]::Floor($elapsed.Elapsed.TotalSeconds)
      if ($remaining -le 0) { $form.Close(); return }
      $countdown.Text = "Automatic denial in $remaining s"
    })
    $elapsed = [System.Diagnostics.Stopwatch]::StartNew()
    $timer.Start()
    # A queued click can arrive before the timer tick after a busy UI thread resumes.
    return $form.ShowDialog() -eq [System.Windows.Forms.DialogResult]::Yes -and $elapsed.Elapsed.TotalSeconds -lt $Seconds
  } finally {
    $timer.Dispose()
    $form.Dispose()
  }
}
