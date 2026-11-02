# =====================================================================
#  Notdienst-Anzeige - Fehn Apotheke
#  Holt regelmaessig die aktuellen Notdienst-Apotheken von
#  aponet.de (offizielle Daten der Bundesapothekerkammer),
#  schreibt sie in daten.js und zeigt anzeige.html im
#  Vollbild (Google Chrome, Kiosk-Modus) an.
#  Stuerzt Chrome ab oder wird es geschlossen, startet das
#  Skript die Anzeige automatisch neu.
# =====================================================================

# ---------------- Einstellungen ----------------
$PLZ               = '26689'  # Standort fuer die Umkreissuche
# Adresse der Fehn Apotheke als Ausgangspunkt fuer die Entfernung (Muehlenstr. 1b)
$Strasse           = "M$([char]0xFC)hlenstr. 1b"
$IntervallMinuten  = 10       # wie oft die Notdienste neu geladen werden
$BrowserStarten    = $true    # $false = nur Daten aktualisieren
$BrowserUeberwachen = $true   # Anzeige neu starten, falls Chrome beendet wurde
# -----------------------------------------------

$ErrorActionPreference = 'Stop'
$Ordner   = Split-Path -Parent $MyInvocation.MyCommand.Path
$DatenJs  = Join-Path $Ordner 'daten.js'
$LogDatei = Join-Path $Ordner 'notdienst.log'
$Basis    = 'https://www.aponet.de'
$ProfilName = 'NotdienstAnzeigeChrome'

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Log($text) {
    $zeile = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $text
    try {
        if ((Test-Path $LogDatei) -and ((Get-Item $LogDatei).Length -gt 500KB)) {
            Move-Item $LogDatei ($LogDatei + '.alt') -Force
        }
        Add-Content -Path $LogDatei -Value $zeile
    } catch {}
}

function Dekodieren($s) {
    if ($null -eq $s) { return '' }
    $s = [regex]::Replace($s, '<[^>]+>', ' ')
    $s = [System.Net.WebUtility]::HtmlDecode($s)
    return ($s -replace '\s+', ' ').Trim()
}

function Neuer-Client {
    $wc = New-Object System.Net.WebClient
    $wc.Encoding = [System.Text.Encoding]::UTF8
    $wc.Headers['User-Agent'] = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Notdienst-Anzeige Apotheke'
    $wc.Headers['Accept-Language'] = 'de-DE,de;q=0.9'
    return $wc
}

function Telefon-Formatieren($t) {
    $t = Dekodieren $t
    if ($t -match '^\+49\s*(.*)$') { $t = '0' + $Matches[1] }
    return $t
}

function Zeit-Iso($datum, $uhr) {
    # 29.10.2026 + 08:00 -> 2026-10-29T08:00:00
    $p = $datum.Split('.')
    return ('{0}-{1}-{2}T{3}:00' -f $p[2], $p[1], $p[0], $uhr)
}

function Notdienste-Laden($strasse) {
    # 1) Suchseite laden, um die Formular-Felder (Sicherheits-Token) zu bekommen
    $wc = Neuer-Client
    $seite = $wc.DownloadString("$Basis/notdienstsuche")

    $f = [regex]::Match($seite, '(?s)<form[^>]*id="pharmacy-searchform"[^>]*>.*?</form>')
    if (-not $f.Success) { throw 'Suchformular auf aponet.de nicht gefunden (Seite geaendert?)' }
    $form = $f.Value

    $a = [regex]::Match($form, 'action="([^"]+)"')
    if (-not $a.Success) { throw 'Formular-Adresse nicht gefunden' }
    $action = [System.Net.WebUtility]::HtmlDecode($a.Groups[1].Value)
    if ($action -notmatch '^https?://') { $action = $Basis + $action }

    $werte = New-Object System.Collections.Specialized.NameValueCollection
    foreach ($m in [regex]::Matches($form, '<input[^>]*type="hidden"[^>]*>')) {
        $n = [regex]::Match($m.Value, 'name="([^"]*)"')
        $v = [regex]::Match($m.Value, 'value="([^"]*)"')
        if ($n.Success) {
            $wert = ''
            if ($v.Success) { $wert = [System.Net.WebUtility]::HtmlDecode($v.Groups[1].Value) }
            $werte.Add([System.Net.WebUtility]::HtmlDecode($n.Groups[1].Value), $wert)
        }
    }
    $werte.Add('tx_aponetpharmacy_search[search][plzort]', $PLZ)
    $werte.Add('tx_aponetpharmacy_search[search][date]', '')
    $werte.Add('tx_aponetpharmacy_search[search][street]', $strasse)
    $werte.Add('tx_aponetpharmacy_search[search][radius]', '5')

    # 2) Suche absenden
    $wc2 = Neuer-Client
    $wc2.Headers['Referer'] = "$Basis/notdienstsuche"
    $bytes = $wc2.UploadValues($action, 'POST', $werte)
    $html = [System.Text.Encoding]::UTF8.GetString($bytes)

    $start = $html.IndexOf('id="pharmacy-search-result"')
    if ($start -lt 0) { throw 'Ergebnisliste nicht gefunden (Seite geaendert?)' }
    $html = $html.Substring($start)

    # 3) Eintraege auslesen
    $liste = @()
    $bloecke = $html -split '<li class="list-group-item"'
    for ($i = 1; $i -lt $bloecke.Length; $i++) {
        $b = $bloecke[$i]
        $name = Dekodieren ([regex]::Match($b, '(?s)<h2 class="name">(.*?)</h2>').Groups[1].Value)
        if (-not $name) { continue }
        $zeit = [regex]::Match($b, 'Notdienst vom (\d\d\.\d\d\.\d{4}) um (\d\d:\d\d) Uhr bis (\d\d\.\d\d\.\d{4}) um (\d\d:\d\d) Uhr')
        $dist = [regex]::Match($b, '(\d+(?:[\.,]\d+)?)\s*km')
        $km = $null
        if ($dist.Success) { $km = [double]::Parse($dist.Groups[1].Value.Replace(',', '.'), [Globalization.CultureInfo]::InvariantCulture) }

        $eintrag = [ordered]@{
            name    = $name
            strasse = Dekodieren ([regex]::Match($b, '(?s)<span class="strasse">(.*?)</span>').Groups[1].Value)
            plz     = Dekodieren ([regex]::Match($b, '(?s)<span class="plz">(.*?)</span>').Groups[1].Value)
            ort     = Dekodieren ([regex]::Match($b, '(?s)<span class="ort">(.*?)</span>').Groups[1].Value)
            telefon = Telefon-Formatieren ([regex]::Match($b, '(?s)Tel:\s*</span>\s*<a[^>]*>(.*?)</a>').Groups[1].Value)
            km      = $km
            von     = $null
            bis     = $null
        }
        if ($zeit.Success) {
            $eintrag.von = Zeit-Iso $zeit.Groups[1].Value $zeit.Groups[2].Value
            $eintrag.bis = Zeit-Iso $zeit.Groups[3].Value $zeit.Groups[4].Value
        }
        $liste += New-Object PSObject -Property $eintrag
    }
    return ,$liste
}

function Daten-Schreiben($apotheken, $ok, $fehler, $letzterErfolg) {
    $obj = [ordered]@{
        plz           = $PLZ
        ok            = $ok
        fehler        = $fehler
        stand         = (Get-Date -Format 's')
        letzterErfolg = $letzterErfolg
        apotheken     = @($apotheken | Where-Object { $_ })
    }
    $json = ConvertTo-Json -InputObject $obj -Depth 5
    $inhalt = "window.NOTDIENST = $json;"
    $tmp = $DatenJs + '.tmp'
    [System.IO.File]::WriteAllText($tmp, $inhalt, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -Path $tmp -Destination $DatenJs -Force
}

# ---------------- Browser (Google Chrome) ----------------
function Chrome-Finden {
    $kandidaten = @(
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
        "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
    )
    foreach ($schluessel in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe',
                              'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe')) {
        try { $kandidaten += (Get-ItemProperty -Path $schluessel -ErrorAction Stop).'(default)' } catch {}
    }
    return $kandidaten | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}

function Edge-Finden {
    $kandidaten = @(
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
    )
    return $kandidaten | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}

function Browser-Laeuft {
    try {
        $p = Get-CimInstance Win32_Process -Filter "Name='chrome.exe' OR Name='msedge.exe'" -ErrorAction Stop |
             Where-Object { $_.CommandLine -like "*$ProfilName*" }
        return [bool]$p
    } catch { return $true }   # im Zweifel nicht doppelt starten
}

function Browser-Starten {
    $url    = 'file:///' + ((Join-Path $Ordner 'anzeige.html') -replace '\\', '/')
    $profil = Join-Path $env:LOCALAPPDATA $ProfilName
    $argumente = @(
        '--kiosk', "`"$url`"",
        "--user-data-dir=`"$profil`"",
        '--no-first-run', '--no-default-browser-check',
        '--disable-session-crashed-bubble', '--noerrdialogs', '--disable-infobars',
        '--disable-features=Translate,TranslateUI', '--disable-translate',
        '--overscroll-history-navigation=0', '--disable-pinch',
        '--check-for-update-interval=31536000'
    )
    $chrome = Chrome-Finden
    if ($chrome) {
        Start-Process -FilePath $chrome -ArgumentList $argumente
        Log 'Anzeige in Google Chrome gestartet'
        return
    }
    $edge = Edge-Finden
    if ($edge) {
        Log 'Google Chrome nicht gefunden - starte Microsoft Edge als Ersatz'
        Start-Process -FilePath $edge -ArgumentList ($argumente + '--edge-kiosk-type=fullscreen')
        return
    }
    Log 'Weder Chrome noch Edge gefunden - oeffne Standardbrowser'
    Start-Process $url
}

# ---------------- Hauptprogramm ----------------
Log "Start (PLZ $PLZ, alle $IntervallMinuten Minuten, Browser: Chrome)"

$letzteListe = @()
$letzterErfolg = $null
if (Test-Path $DatenJs) {
    try {
        $alt = Get-Content $DatenJs -Raw -Encoding UTF8
        $alt = $alt -replace '^\s*window\.NOTDIENST\s*=\s*', '' -replace ';\s*$', ''
        $altObj = $alt | ConvertFrom-Json
        $letzteListe = @($altObj.apotheken)
        $letzterErfolg = $altObj.letzterErfolg
    } catch {}
}

$naechsterAbruf = Get-Date
$browserGestartet = $false
while ($true) {
    if ((Get-Date) -ge $naechsterAbruf) {
        try {
            # Suche ab unserer Adresse; klappt das nicht, ab der PLZ
            $liste = $null
            if ($Strasse) { try { $liste = Notdienste-Laden $Strasse } catch { Log "Hinweis: Suche mit Adresse fehlgeschlagen ($($_.Exception.Message)) - nehme PLZ" } }
            if (-not $liste -or $liste.Count -eq 0) { $liste = Notdienste-Laden '' }
            $letzteListe = $liste
            $letzterErfolg = Get-Date -Format 's'
            Daten-Schreiben $liste $true $null $letzterErfolg
            Log ("OK - {0} Apotheken" -f $liste.Count)
            $naechsterAbruf = (Get-Date).AddMinutes($IntervallMinuten)
        } catch {
            $msg = $_.Exception.Message
            Log "FEHLER: $msg"
            try { Daten-Schreiben $letzteListe $false $msg $letzterErfolg } catch {}
            # bei Fehlern nach 1 Minute erneut versuchen
            $naechsterAbruf = (Get-Date).AddMinutes(1)
        }
    }

    if ($BrowserStarten) {
        if (-not $browserGestartet) {
            if (-not (Browser-Laeuft)) { Browser-Starten }
            $browserGestartet = $true
        } elseif ($BrowserUeberwachen -and -not (Browser-Laeuft)) {
            Log 'Anzeige war geschlossen - starte neu'
            Browser-Starten
        }
    }

    Start-Sleep -Seconds 60
}
