<#
.SYNOPSIS
  ESP32 olmadan uygulamayı denemek için sahte "test cihazı".

.DESCRIPTION
  ESP32 ile aynı protokolü kullanır (docs/KURULUM.md "Cihaz veri protokolü"):
  cihaz hesabını açar, cihazlar/{id} ve paneller/{id} belgelerini oluşturur ve
  son birkaç günün 10 dakikalık ÖRNEK (gerçek olmayan) ölçümlerini yazar.

  Varsayılan cihaz ID'si TEST-0001'dir; gerçek cihazınızla karışmaz.
  Proje ID ve API anahtarı lib/firebase_options.dart dosyasından okunur.

  Donanım gelince test verisini silin: Firebase konsolu > Firestore'da
  paneller/TEST-0001 ve cihazlar/TEST-0001 belgeleri (alt koleksiyonlarıyla),
  Authentication'da cihaz-test-0001@solarapp.local kullanıcısı.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\test_cihazi.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\test_cihazi.ps1 -Kirli
#>
param(
  [string]$CihazId = "TEST-0001",
  [string]$Anahtar = "test-cihazi-anahtari-degistirmeyin",
  [string]$EslestirmeKodu = "Test-Kodu-2468",
  [double]$Gun = 4,          # kaç günlük geçmiş üretilsin (en fazla 6)
  [switch]$Kirli,            # son 4 saatte üretimi yarıya düşürür (verim uyarısını denemek için)
  [string]$ProjeId,
  [string]$ApiKey
)
$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture

# --- Proje bilgileri ---
if (-not $ProjeId -or -not $ApiKey) {
  $opt = Join-Path $PSScriptRoot "..\lib\firebase_options.dart"
  $metin = Get-Content $opt -Raw
  if (-not $ProjeId) { $ProjeId = [regex]::Match($metin, "projectId:\s*'([^']+)'").Groups[1].Value }
  if (-not $ApiKey)  { $ApiKey  = [regex]::Match($metin, "apiKey:\s*'([^']+)'").Groups[1].Value }
}
if (-not $ProjeId -or -not $ApiKey) { throw "Proje ID / API anahtarı bulunamadı. -ProjeId ve -ApiKey verin." }
if ($Gun -gt 6) { $Gun = 6 }   # kurallar 7 günden eski ölçümü kabul etmez
Write-Host "Proje: $ProjeId  Cihaz: $CihazId"

function Post-Json($url, $govde, $token) {
  $json = $govde | ConvertTo-Json -Depth 20 -Compress
  $h = @{}
  if ($token) { $h["Authorization"] = "Bearer $token" }
  try {
    return Invoke-RestMethod -Method Post -Uri $url -Headers $h -ContentType "application/json; charset=utf-8" `
      -Body ([Text.Encoding]::UTF8.GetBytes($json))
  } catch {
    # PowerShell 5.1 hata yanıtının gövdesini ErrorDetails'e koymayabilir; akıştan okunur
    $msg = $null
    if ($_.ErrorDetails -and $_.ErrorDetails.Message) { $msg = $_.ErrorDetails.Message }
    elseif ($_.Exception.Response) {
      try {
        $akis = $_.Exception.Response.GetResponseStream()
        if ($akis.CanSeek) { $akis.Position = 0 }
        $msg = (New-Object IO.StreamReader($akis)).ReadToEnd()
      } catch {}
    }
    if (-not $msg) { $msg = $_.Exception.Message }
    throw "İstek başarısız ($url): $msg"
  }
}

# --- 1. Giriş (hesap yoksa oluştur) ---
$eposta = "cihaz-$($CihazId.ToLower())@solarapp.local"
$auth = @{ email = $eposta; password = $Anahtar; returnSecureToken = $true }
$base = "https://identitytoolkit.googleapis.com/v1/accounts"
try {
  $r = Post-Json "$base`:signInWithPassword?key=$ApiKey" $auth $null
  Write-Host "Giriş yapıldı: $eposta"
} catch {
  $girisHatasi = "$_"
  if ($girisHatasi -match "CONFIGURATION_NOT_FOUND|OPERATION_NOT_ALLOWED") {
    throw "Firebase konsolunda Authentication > Sign-in method > Email/Password etkin değil."
  }
  if ($girisHatasi -match "API key not valid|API_KEY_INVALID|blocked") {
    throw "API anahtarı reddedildi. Konsoldaki Web API anahtarını -ApiKey AIza... ile verin.`n$girisHatasi"
  }
  # Hesap yok (EMAIL_NOT_FOUND / INVALID_LOGIN_CREDENTIALS): oluşturulur
  try {
    $r = Post-Json "$base`:signUp?key=$ApiKey" $auth $null
    Write-Host "Cihaz hesabı oluşturuldu: $eposta"
  } catch {
    if ("$_" -match "EMAIL_EXISTS") {
      throw "$eposta hesabı başka bir anahtarla açılmış. -Anahtar ile doğru anahtarı verin veya Authentication'dan bu kullanıcıyı silin."
    }
    if ("$_" -match "CONFIGURATION_NOT_FOUND|OPERATION_NOT_ALLOWED") {
      throw "Firebase konsolunda Authentication > Sign-in method > Email/Password etkin değil."
    }
    throw "Giriş: $girisHatasi`nKayıt: $_"
  }
}
$token = $r.idToken

$docs = "projects/$ProjeId/databases/(default)/documents"
$commitUrl = "https://firestore.googleapis.com/v1/$docs`:commit"
function D([double]$v) { @{ doubleValue = [math]::Round($v, 4) } }

# --- 2. Kayıt ---
Post-Json $commitUrl @{ writes = @(@{
  update = @{ name = "$docs/cihazlar/$CihazId"; fields = @{ eslestirmeKodu = @{ stringValue = $EslestirmeKodu } } }
  updateTransforms = @(@{ fieldPath = "olusturma"; setToServerValue = "REQUEST_TIME" })
}) } $token | Out-Null

$panelVar = $true
try {
  Invoke-RestMethod -Uri "https://firestore.googleapis.com/v1/$docs/paneller/$CihazId" -Headers @{ Authorization = "Bearer $token" } | Out-Null
} catch { $panelVar = $false }
if (-not $panelVar) {
  Post-Json $commitUrl @{ writes = @(@{
    update = @{ name = "$docs/paneller/$CihazId"; fields = @{
      ad = @{ stringValue = "Test Paneli" }; cihazId = @{ stringValue = $CihazId }
      enlem = (D 39.92); boylam = (D 32.85); kapasiteW = (D 1.8)
      olcumAraligiDk = @{ integerValue = "10" }; uyeUidler = @{ arrayValue = @{} }
    } }
    currentDocument = @{ exists = $false }
    updateTransforms = @(@{ fieldPath = "olusturmaTarihi"; setToServerValue = "REQUEST_TIME" })
  }) } $token | Out-Null
  Write-Host "Panel oluşturuldu."
}

# --- 3. Örnek ölçümler (10 dakikada bir) ---
# Türkiye saatiyle 07:30-17:00 arası güneş; bulut, panel ısınması ve 33 ohm yük benzetilir.
$rnd = New-Object Random
$simdi = [DateTime]::UtcNow
$t = $simdi.AddDays(-$Gun).AddMinutes(10)
$t = $t.AddMinutes(-($t.Minute % 10)).AddSeconds(-$t.Second)
$yazmalar = New-Object System.Collections.ArrayList
$bulut = 1.0; $sonSaat = -1; $toplam = 0
while ($t -lt $simdi) {
  $yerel = $t.AddHours(3)
  $saat = $yerel.Hour + $yerel.Minute / 60.0
  if ($yerel.Hour -ne $sonSaat) { $bulut = 0.65 + 0.35 * $rnd.NextDouble(); $sonSaat = $yerel.Hour }
  $g = 0.0
  if ($saat -gt 7.5 -and $saat -lt 17) { $g = 750 * [math]::Sin([math]::PI * ($saat - 7.5) / 9.5) * $bulut }
  $panelSic = 8 + $g * 0.035
  $geff = $g * (1 - 0.004 * ($panelSic - 25))
  $p = if ($geff -gt 0) { 1.6 * [math]::Pow($geff / 1000, 1.1) * (0.96 + 0.08 * $rnd.NextDouble()) } else { 0 }
  if ($Kirli -and ($simdi - $t).TotalHours -lt 4) { $p *= 0.5 }
  $v = [math]::Sqrt($p * 33); $i = if ($v -gt 0) { $v / 33 } else { 0 }
  $id = "{0}-{1:x8}" -f [int][math]::Floor(($t - [DateTime]'1970-01-01').TotalSeconds), $rnd.Next()
  [void]$yazmalar.Add(@{
    update = @{ name = "$docs/paneller/$CihazId/dakikalik/$id"; fields = @{
      akim = (D $i); gerilim = (D $v); guc = (D $p); isinim = (D $g)
      panel_sicaklik = (D $panelSic); ortam_sicaklik = (D (8 + $g * 0.006)); ortam_nem = (D 55)
      zaman_damgasi = @{ timestampValue = $t.ToString("yyyy-MM-ddTHH:mm:ssZ", $inv) }
    } }
    currentDocument = @{ exists = $false }
  })
  $t = $t.AddMinutes(10)
}

for ($k = 0; $k -lt $yazmalar.Count; $k += 100) {
  $parca = @($yazmalar[$k..([math]::Min($k + 99, $yazmalar.Count - 1))])
  $son = $parca[-1].update.fields.zaman_damgasi.timestampValue
  $sonMs = [int64](([DateTime]::Parse($son, $inv).ToUniversalTime() - [DateTime]'1970-01-01').TotalMilliseconds)
  $parca += @{
    update = @{ name = "$docs/paneller/$CihazId"; fields = @{ sonOlcumMs = @{ integerValue = "$sonMs" } } }
    updateMask = @{ fieldPaths = @("sonOlcumMs") }
    updateTransforms = @(@{ fieldPath = "sonOlcum"; setToServerValue = "REQUEST_TIME" })
    currentDocument = @{ exists = $true }
  }
  Post-Json $commitUrl @{ writes = $parca } $token | Out-Null
  $toplam += $parca.Count - 1
  Write-Host "  $toplam / $($yazmalar.Count) ölçüm yazıldı"
}

Write-Host ""
Write-Host "Hazır. Uygulamada 'Cihaz ID ile kayıt olun':"
Write-Host "  Cihaz ID:         $CihazId"
Write-Host "  Eşleştirme kodu:  $EslestirmeKodu"
