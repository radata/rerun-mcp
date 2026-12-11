<#
.SYNOPSIS
  Sets up a shared mailbox for use with Rerun (and people): the mailbox, Full Access and Send As for the
  given accounts (no automapping), its time zone, and folders that empty themselves (retention tags).
  Safe to run again: what exists is left as it is and reported.

.DESCRIPTION
  Run in Azure Cloud Shell (PowerShell) as an Exchange admin. It uses two connections:
    - Exchange Online (Connect-ExchangeOnline): mailbox, permissions, time zone, checks.
    - Microsoft Graph (Connect-MgGraph, device code): the folders and their retention tags. Exchange
      PowerShell cannot create folders in another mailbox or tag them; Graph can, as the signed-in
      account, which therefore needs Full Access on the mailbox (pass yourself in -Delegates).

  The Graph sign-in comes first (a code to enter within 2 minutes), so the rest runs unattended.
  Full Access, and a new mailbox, take 5-60 minutes to become active: before the folders the script
  checks once a minute whether the mailbox opens, up to -WaitMinutes (default 15; Cloud Shell ends an idle
  session after about 20). Not ready by then: run it again later with -FoldersOnly, the rest is done.

.EXAMPLE
  ./new-shared-mailbox.ps1 -Address info@yourcompany.com -DisplayName "Info" -Delegates you@yourcompany.com

.EXAMPLE
  # only the folders, other names and tags, at the top level instead of under the Inbox
  ./new-shared-mailbox.ps1 -Address info@yourcompany.com -FoldersOnly -Parent msgfolderroot `
      -Folders @{ '___1W_DELETE' = '1 Week Delete'; '___3M_DELETE' = '3 Month Delete' }
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)] [string] $Address,
  [string]   $DisplayName,
  [string[]] $Delegates = @(),
  [string]   $TimeZone = 'W. Europe Standard Time',
  # folder name -> retention tag name (a Personal tag in the mailbox's retention policy)
  [System.Collections.IDictionary] $Folders = [ordered]@{ '___1W_DELETE' = '1 Week Delete'; '___1M_DELETE' = '1 Month Delete'; '___1Y_DELETE' = '1 Year Delete' },
  # where the folders go: inbox, or msgfolderroot for the top level
  [string]   $Parent = 'inbox',
  [switch]   $NoSendAs,
  [switch]   $FoldersOnly,
  [switch]   $SkipFolders,
  [int]      $WaitMinutes = 15
)
$ErrorActionPreference = 'Stop'
$Version = '2026-12-11.2'
function Ok($m)   { Write-Host "  ✓ $m" -ForegroundColor Green }
function Note($m) { Write-Host "  ○ $m" -ForegroundColor Yellow }
function Bad($m)  { Write-Host "  ✗ $m" -ForegroundColor Red }
Write-Host "Rerun shared mailbox  v$Version · $Address"

# ---- Exchange Online
if (-not (Get-Command Get-Mailbox -ErrorAction SilentlyContinue)) { Connect-ExchangeOnline -ShowBanner:$false }

# ---- Microsoft Graph sign-in now, while you are here (the folders need it at the end)
if (-not $SkipFolders) {
  $ctx = Get-MgContext -ErrorAction SilentlyContinue
  if (-not $ctx -or $ctx.Scopes -notcontains 'Mail.ReadWrite.Shared') {
    Note "Microsoft Graph sign-in (for the folders): open the page below and enter the code within 2 minutes"
    try { Connect-MgGraph -Scopes 'Mail.ReadWrite.Shared' -UseDeviceCode -NoWelcome }
    catch { Bad "Graph sign-in failed: $($_.Exception.Message)"; Note "Run it again, or add -SkipFolders to do the rest without the folders."; return }
  }
  Ok "Graph: signed in as $((Get-MgContext).Account)"
}

if (-not $FoldersOnly) {
  Write-Host "`n[1/4] Mailbox"
  $mb = Get-Mailbox -Identity $Address -ErrorAction SilentlyContinue
  if ($mb) {
    if ($mb.RecipientTypeDetails -ne 'SharedMailbox') { Bad "$Address exists but is a $($mb.RecipientTypeDetails), not a shared mailbox: stopping"; return }
    Ok "exists ($($mb.DisplayName))"
  } else {
    if (-not $DisplayName) { $DisplayName = $Address.Split('@')[0] }
    $alias = ($Address.Split('@')[0] -replace '[^A-Za-z0-9._-]', '')
    $mb = New-Mailbox -Shared -Name $DisplayName -DisplayName $DisplayName -Alias $alias -PrimarySmtpAddress $Address
    Ok "created ($DisplayName)"
  }

  Write-Host "`n[2/4] Access (Full Access without automapping$(if (-not $NoSendAs) {', Send As'}))"
  if (-not $Delegates) { Note "no -Delegates given: nobody gets access" }
  foreach ($d in $Delegates) {
    $has = Get-MailboxPermission -Identity $Address -User $d -ErrorAction SilentlyContinue | Where-Object { $_.AccessRights -contains 'FullAccess' -and -not $_.IsInherited }
    if ($has) { Ok "${d}: Full Access already" }
    else { Add-MailboxPermission -Identity $Address -User $d -AccessRights FullAccess -AutoMapping $false | Out-Null; Ok "${d}: Full Access given (active in 5-60 min)" }
    if (-not $NoSendAs) {
      $sa = Get-RecipientPermission -Identity $Address -Trustee $d -ErrorAction SilentlyContinue | Where-Object { $_.AccessRights -contains 'SendAs' }
      if ($sa) { Ok "${d}: Send As already" }
      else { Add-RecipientPermission -Identity $Address -Trustee $d -AccessRights SendAs -Confirm:$false | Out-Null; Ok "${d}: Send As given (active in 5-60 min)" }
    }
  }

  Write-Host "`n[3/4] Time zone"
  $tz = (Get-MailboxRegionalConfiguration -Identity $Address).TimeZone
  if ($tz -eq $TimeZone) { Ok "$TimeZone already" }
  else { Set-MailboxRegionalConfiguration -Identity $Address -TimeZone $TimeZone; Ok "$TimeZone (was: $(if ($tz) {$tz} else {'none'}))" }
}

if ($SkipFolders) { Write-Host "`nFolders skipped."; return }

# ---- Retention tags: must exist and be in the mailbox's retention policy, or Exchange ignores them
Write-Host "`n[4/4] Folders that empty themselves ($Parent)"
$policyName = (Get-Mailbox -Identity $Address).RetentionPolicy
if (-not $policyName) { $policyName = 'Default MRM Policy' }
$policy = Get-RetentionPolicy -Identity $policyName
$tags = @{}
foreach ($t in ($Folders.Values | Select-Object -Unique)) {
  $tag = Get-RetentionPolicyTag -Identity $t -ErrorAction SilentlyContinue
  if (-not $tag) { Bad "retention tag '$t' does not exist in this tenant"; return }
  if ($tag.Type -ne 'Personal') { Bad "retention tag '$t' is a $($tag.Type) tag; a folder needs a Personal tag"; return }
  if (-not ($policy.RetentionPolicyTagLinks | Where-Object { $_.ToString() -eq $tag.Name -or $_.DistinguishedName -eq $tag.DistinguishedName })) {
    Bad "'$t' is not in the policy '$policyName' of this mailbox: add it (Set-RetentionPolicy '$policyName' -RetentionPolicyTagLinks @{Add='$t'})"; return
  }
  $tags[$t] = $tag
}
Ok "tags in policy '$policyName': $($tags.Keys -join ', ')"

# ---- Microsoft Graph: create the folders and tag them as Outlook's "Assign policy" does
# (folder properties PR_POLICY_TAG = tag GUID, PR_RETENTION_PERIOD = days, PR_RETENTION_FLAGS = explicit
#  personal tag, rescan). Verified afterwards with Get-MailboxFolderStatistics.
$me = (Get-MgContext).Account
$base = "https://graph.microsoft.com/v1.0/users/$Address/mailFolders/$Parent/childFolders"
# Wait until the signed-in account can open the mailbox (new mailbox / fresh Full Access: 5-60 min)
$deadline = (Get-Date).AddMinutes($WaitMinutes); $existing = $null; $first = $true
while ($true) {
  try { $existing = @((Invoke-MgGraphRequest -Method GET -Uri "$base`?`$top=200&`$select=id,displayName").value); break }
  catch {
    if ("$_" -notmatch 'ErrorFolderNotFound|ErrorAccessDenied|MailboxNotEnabledForRESTAPI|ResourceNotFound|404|403') { throw }
    if ((Get-Date) -ge $deadline) {
      Bad "$me still cannot open $Address after $WaitMinutes min (Full Access not active yet, or not given)."
      Note "The rest is done. Later: ./new-shared-mailbox.ps1 -Address $Address -FoldersOnly"; return
    }
    if ($first) { Note "$me cannot open $Address yet; checking once a minute, up to $WaitMinutes min (Ctrl+C to stop)"; $first = $false }
    Write-Host "    $(Get-Date -Format HH:mm) not yet" -ForegroundColor DarkGray
    Start-Sleep -Seconds 60
  }
}
Ok "$me can open $Address"
foreach ($name in $Folders.Keys) {
  $tag  = $tags[$Folders[$name]]
  $days = if ($tag.AgeLimitForRetention) { [int]([TimeSpan]$tag.AgeLimitForRetention).TotalDays } else { 0 }
  $props = @(
    @{ id = 'Binary 0x3019';  value = [Convert]::ToBase64String(([Guid]$tag.RetentionId).ToByteArray()) }  # PR_POLICY_TAG
    @{ id = 'Integer 0x301D'; value = '137' }                                                            # PR_RETENTION_FLAGS: explicit (1) + personal (8) + needs rescan (128)
    @{ id = 'Integer 0x301A'; value = "$days" }                                                          # PR_RETENTION_PERIOD (days)
  )
  $folder = $existing | Where-Object { $_.displayName -eq $name } | Select-Object -First 1
  if ($folder) { $id = $folder.id; $what = 'exists' }
  else { $id = (Invoke-MgGraphRequest -Method POST -Uri $base -Body (@{ displayName = $name } | ConvertTo-Json)).id; $what = 'created' }
  Invoke-MgGraphRequest -Method PATCH -Uri "https://graph.microsoft.com/v1.0/users/$Address/mailFolders/$id" `
    -Body (@{ singleValueExtendedProperties = $props } | ConvertTo-Json -Depth 4) | Out-Null
  Ok "${name}: $what, tag '$($tag.Name)' set"
}

# ---- Check what Exchange itself reports (the tag on the shared mailbox's folder, not on yours)
Write-Host "`nCheck (Exchange):"
$scope = if ($Parent -eq 'inbox') { 'Inbox' } else { 'All' }
$stats = Get-MailboxFolderStatistics -Identity $Address -FolderScope $scope | Where-Object { $Folders.Contains($_.Name) }
$allOk = $true
foreach ($name in $Folders.Keys) {
  $s = $stats | Where-Object Name -eq $name | Select-Object -First 1
  if ($s -and $s.DeletePolicy -eq $Folders[$name]) { Ok "$name -> $($s.DeletePolicy)" }
  else { $allOk = $false; Bad "$name -> $(if ($s) { if ($s.DeletePolicy) {$s.DeletePolicy} else {'no tag'} } else {'folder not found'}) (expected $($Folders[$name]))" }
}
if (-not $allOk) { Note "Exchange may take a few minutes to report it; run the check again, or set it in Outlook on the web: right-click the folder → Assign policy." }
else { Write-Host "`nDone. Exchange runs retention on its own schedule (up to ~a week); now: Start-ManagedFolderAssistant $Address" }
