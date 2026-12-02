# =====================================================================
#  Planner - resumen diario
#  Lo lanza el Programador de tareas de Windows a la hora elegida en
#  Ajustes > Avisos. Lee tus datos y la carpeta del equipo y te avisa de
#  lo vencido, lo de hoy y lo próximo: con un aviso de Windows y/o con un
#  correo que sale de tu propio Outlook. No guarda contraseñas.
#
#    -Prueba         envía aunque ya se haya enviado hoy o no haya nada
#    -Vista <ruta>   no envía nada: deja el correo en <ruta> (html)
# =====================================================================

param([switch]$Prueba, [string]$Vista = "")
$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

$Base     = Split-Path -Parent $PSCommandPath
$LocalDir = Join-Path $env:LOCALAPPDATA "Planner"
if (-not (Test-Path $LocalDir)) { New-Item -ItemType Directory -Path $LocalDir -Force | Out-Null }
$MisDatos = Join-Path $LocalDir "mis-datos.json"
$Ultimo   = Join-Path $LocalDir "avisos-ultimo.json"
$Registro = Join-Path $LocalDir "avisos.log"
$Utf8     = New-Object System.Text.UTF8Encoding($false)
$Es       = [Globalization.CultureInfo]"es-ES"

function LeerJson([string]$ruta) {
    if (-not (Test-Path $ruta)) { return $null }
    try { return ([IO.File]::ReadAllText($ruta, [Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json) }
    catch { return $null }
}
function Prop($o, [string]$n, $def) {
    if ($null -eq $o) { return $def }
    $p = $o.PSObject.Properties[$n]
    if ($null -eq $p -or $null -eq $p.Value) { return $def }
    return $p.Value
}
function Anotar([string]$texto, [bool]$ok) {
    $o = [ordered]@{ fecha = (Get-Date).ToString("yyyy-MM-dd"); hora = (Get-Date).ToString("HH:mm")
                     ok = $ok; prueba = [bool]$Prueba; texto = $texto }
    [IO.File]::WriteAllText($Ultimo, ($o | ConvertTo-Json -Compress), $Utf8)
    [IO.File]::AppendAllText($Registro, ((Get-Date).ToString("yyyy-MM-dd HH:mm") + "  " + $texto + "`r`n"), $Utf8)
}
function Antes([string]$a, [string]$b) { return [string]::CompareOrdinal($a, $b) -lt 0 }
function NombreProyecto($proyectos, $id) {
    if (-not $id) { return "" }
    foreach ($p in @($proyectos)) { if ($p -and $p.id -eq $id) { return [string]$p.name } }
    return ""
}
function FechaCorta([string]$k) {
    if (-not $k) { return "" }
    try { return [datetime]::ParseExact($k, "yyyy-MM-dd", $null).ToString("ddd d MMM", $Es) } catch { return $k }
}
function EscHtml([string]$s) { return [Net.WebUtility]::HtmlEncode($s) }
function EscXml([string]$s) { return [Security.SecurityElement]::Escape($s) }

# ---------------------------------------------------------------- datos
$d = LeerJson $MisDatos
if ($null -eq $d -or $null -eq $d.owner) {
    Anotar "Sin datos todavía: abre el Planner con «Iniciar Planner.bat» y define tu nombre." $false
    exit 1
}
$yo    = [string]$d.owner.id
$set   = Prop $d "settings" $null
$cfg   = Prop $set "avisos" $null
$marca = Prop $set "marca" $null

$porWindows = [bool](Prop $cfg "windows" $true)
$porCorreo  = [bool](Prop $cfg "correo" $false)
$para       = ([string](Prop $cfg "email" "")).Trim()
$verVenc    = [bool](Prop $cfg "vencidas" $true)
$verHoy     = [bool](Prop $cfg "hoy" $true)
$verAsig    = [bool](Prop $cfg "asignadas" $true)
$verAcu     = [bool](Prop $cfg "acuerdos" $true)
$prox       = [int](Prop $cfg "proximos" 3)
$app        = [string](Prop $marca "nombre" ""); if (-not $app) { $app = "Planner" }
$acento     = [string](Prop $marca "color" ""); if ($acento -notmatch '^#[0-9a-fA-F]{6}$') { $acento = "#2563eb" }

$hoy    = (Get-Date).ToString("yyyy-MM-dd")
$limite = (Get-Date).AddDays($prox).ToString("yyyy-MM-dd")

# Una vez al día: si la tarea se repite (equipo encendido tarde, reinicio...) no insiste.
if (-not $Prueba -and -not $Vista) {
    $u = LeerJson $Ultimo
    if ($u -and $u.fecha -eq $hoy -and $u.ok -and -not $u.prueba) { exit 0 }
}

# --------------------------------------------------------- mis tareas
$vencidas = New-Object System.Collections.ArrayList
$deHoy    = New-Object System.Collections.ArrayList
$proximas = New-Object System.Collections.ArrayList
$asignadas= New-Object System.Collections.ArrayList
$acuerdos = New-Object System.Collections.ArrayList

foreach ($t in @($d.tasks)) {
    if ($null -eq $t -or $t.status -eq "hecha" -or -not $t.due) { continue }
    $asig = [string](Prop $t "asignadaA" "")
    if ($asig -and $asig -ne $yo) { continue }          # la lleva otra persona: el aviso es suyo
    $fila = [pscustomobject]@{ titulo = [string]$t.title; detalle = (NombreProyecto $d.projects $t.projectId); vence = [string]$t.due }
    if (Antes $t.due $hoy)                                  { [void]$vencidas.Add($fila) }
    elseif ($t.due -eq $hoy)                                { [void]$deHoy.Add($fila) }
    elseif ($prox -gt 0 -and -not (Antes $limite $t.due))   { [void]$proximas.Add($fila) }
}

# --------------------------- lo que otros me piden, y acuerdos de reunión
$respondidas = @{}
foreach ($a in @($d.aportes)) { if ($a -and (Prop $a "respuesta" "")) { $respondidas[[string]$a.taskId] = $true } }
$reuniones = New-Object System.Collections.ArrayList
foreach ($r in @($d.reuniones)) { if ($r) { [void]$reuniones.Add($r) } }

foreach ($arch in @(Get-ChildItem -Path $Base -Filter "tareas-*.json" -File -ErrorAction SilentlyContinue)) {
    $f = LeerJson $arch.FullName
    if ($null -eq $f -or $null -eq $f.owner -or $f.owner.id -eq $yo) { continue }
    foreach ($t in @($f.tasks)) {
        if ($t -and $t.asignadaA -eq $yo -and $t.status -ne "hecha" -and -not $respondidas[[string]$t.id]) {
            $det = [string]$f.owner.nombre; $pn = NombreProyecto $f.projects $t.projectId
            if ($pn) { $det = $pn + " · de " + $det } else { $det = "de " + $det }
            [void]$asignadas.Add([pscustomobject]@{ titulo = [string]$t.title; detalle = $det; vence = [string](Prop $t "due" "") })
        }
    }
    foreach ($r in @($f.reuniones)) { if ($r) { [void]$reuniones.Add($r) } }
}

$vistos = @{}
foreach ($r in $reuniones) {
    foreach ($a in @($r.acuerdos)) {
        if ($null -eq $a -or $vistos[[string]$a.id]) { continue }
        $vistos[[string]$a.id] = $true
        if ($a.estado -eq "cerrado" -or -not $a.due) { continue }
        if (@($a.quienes) -notcontains $yo) { continue }
        if (Antes $limite ([string]$a.due)) { continue }
        [void]$acuerdos.Add([pscustomobject]@{ titulo = [string]$a.text; detalle = ("reunión del " + (FechaCorta ([string]$r.fecha))); vence = [string]$a.due })
    }
}

# ------------------------------------------------------------ secciones
$secciones = New-Object System.Collections.ArrayList
function Seccion([string]$nombre, [string]$corto, $filas, [string]$color, [bool]$ver) {
    if (-not $ver -or $filas.Count -eq 0) { return }
    $orden = @($filas | Sort-Object { if ($_.vence) { $_.vence } else { "9999" } })
    [void]$secciones.Add([pscustomobject]@{ nombre = $nombre; corto = $corto; filas = $orden; color = $color })
}
$n = $vencidas.Count;  Seccion "Vencidas" ("$n vencida"   + $(if ($n -gt 1) { "s" } else { "" })) $vencidas  "#b91c1c" $verVenc
$n = $deHoy.Count;     Seccion "Vencen hoy" ("$n vence"   + $(if ($n -gt 1) { "n" } else { "" }) + " hoy") $deHoy $acento $verHoy
$n = $proximas.Count;  Seccion ("Próximos " + $prox + " día" + $(if ($prox -gt 1) { "s" } else { "" })) ("$n próxima" + $(if ($n -gt 1) { "s" } else { "" })) $proximas "#4d4d4d" ($prox -gt 0)
$n = $asignadas.Count; Seccion "Te las han asignado" ("$n asignada" + $(if ($n -gt 1) { "s" } else { "" })) $asignadas "#4d4d4d" $verAsig
$n = $acuerdos.Count;  Seccion "Acuerdos de reunión a tu cargo" ("$n acuerdo" + $(if ($n -gt 1) { "s" } else { "" })) $acuerdos "#4d4d4d" $verAcu

if ($secciones.Count -eq 0 -and -not $Prueba -and -not $Vista) {
    Anotar "Nada que avisar hoy." $true
    exit 0
}

$resumen = if ($secciones.Count) { ($secciones | ForEach-Object { $_.corto }) -join " · " } else { "todo al día" }
$asunto  = $app + " · " + $resumen

# ------------------------------------------------------------ el correo
$cuerpo = New-Object Text.StringBuilder
[void]$cuerpo.Append('<div style="font-family:Segoe UI,Arial,sans-serif;color:#1a1a1a;max-width:640px">')
[void]$cuerpo.Append('<div style="border-left:4px solid ' + $acento + ';padding:2px 0 2px 12px;margin-bottom:14px">' +
    '<div style="font-size:20px;font-weight:600">' + (EscHtml $app) + '</div>' +
    '<div style="color:#666;font-size:13px">Resumen del ' + (Get-Date).ToString("dddd d 'de' MMMM", $Es) + '</div></div>')
if ($secciones.Count -eq 0) {
    [void]$cuerpo.Append('<p style="font-size:14px">Nada pendiente para estos días. Todo al día.</p>')
}
foreach ($s in $secciones) {
    [void]$cuerpo.Append('<div style="font-size:14px;font-weight:600;margin:18px 0 6px;color:' + $s.color + '">' +
        (EscHtml $s.nombre) + ' <span style="color:#999;font-weight:400">(' + $s.filas.Count + ')</span></div>')
    [void]$cuerpo.Append('<table cellpadding="0" cellspacing="0" style="border-collapse:collapse;width:100%;font-size:13px">')
    $i = 0
    foreach ($f in $s.filas) {
        if ($i -ge 25) { break }
        $i++
        $det = if ($f.detalle) { '<br><span style="color:#888;font-size:12px">' + (EscHtml $f.detalle) + '</span>' } else { "" }
        [void]$cuerpo.Append('<tr><td style="padding:7px 8px;border-bottom:1px solid #eee">' + (EscHtml $f.titulo) + $det + '</td>' +
            '<td style="padding:7px 8px;border-bottom:1px solid #eee;white-space:nowrap;color:#666;text-align:right;vertical-align:top">' +
            (EscHtml (FechaCorta $f.vence)) + '</td></tr>')
    }
    [void]$cuerpo.Append('</table>')
    if ($s.filas.Count -gt 25) { [void]$cuerpo.Append('<div style="color:#888;font-size:12px;padding:6px 8px">y ' + ($s.filas.Count - 25) + ' más en el Planner</div>') }
}
[void]$cuerpo.Append('<p style="color:#999;font-size:11.5px;margin-top:22px">Lo envía tu ' + (EscHtml $app) +
    ' desde este equipo. Cámbialo o desactívalo en Ajustes &rarr; Avisos.</p></div>')
$html = $cuerpo.ToString()

if ($Vista) {
    [IO.File]::WriteAllText($Vista, $html, $Utf8)
    Write-Output ("Asunto: " + $asunto)
    exit 0
}

# ------------------------------------------------------------- envíos
function UrlPlanner {
    foreach ($p in 8777, 8778, 8779, 8780, 8781) {
        try {
            $r = Invoke-WebRequest -Uri ("http://localhost:$p/api/estado") -UseBasicParsing -TimeoutSec 2
            if ($r.StatusCode -eq 200) { return "http://localhost:$p/" }
        } catch { }
    }
    return ""
}
function AvisoWindows([string]$titulo, [string[]]$lineas) {
    [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
    $url = UrlPlanner
    $abre = if ($url) { ' activationType="protocol" launch="' + $url + '"' } else { "" }
    $txt = ($lineas | Select-Object -First 2 | ForEach-Object { "<text>" + (EscXml $_) + "</text>" }) -join ""
    $xml = '<toast' + $abre + '><visual><binding template="ToastGeneric"><text>' + (EscXml $titulo) + '</text>' + $txt +
           '</binding></visual></toast>'
    $doc = New-Object Windows.Data.Xml.Dom.XmlDocument
    $doc.LoadXml($xml)
    $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show(
        (New-Object Windows.UI.Notifications.ToastNotification $doc))
}
function EnviarCorreo([string]$a, [string]$tema, [string]$cuerpoHtml) {
    $yaAbierto = @(Get-Process -Name OUTLOOK -ErrorAction SilentlyContinue).Count -gt 0
    $ol = New-Object -ComObject Outlook.Application
    $ns = $ol.GetNamespace("MAPI")
    if (-not $a) {
        try { $a = $ns.CurrentUser.AddressEntry.GetExchangeUser().PrimarySmtpAddress } catch { }
        if (-not $a) { try { $a = $ns.Accounts.Item(1).SmtpAddress } catch { } }
        if (-not $a) { throw "no sé a qué dirección enviarlo; escríbela en Ajustes > Avisos" }
    }
    $m = $ol.CreateItem(0)
    $m.To = $a
    $m.Subject = $tema
    $m.HTMLBody = $cuerpoHtml
    $m.Send()
    if (-not $yaAbierto) {
        # Outlook se abrió solo para esto: esperar a que salga el correo antes de cerrarlo
        try { $ns.SendAndReceive($false) } catch { }
        $salida = $ns.GetDefaultFolder(4)
        for ($i = 0; $i -lt 40 -and $salida.Items.Count -gt 0; $i++) { Start-Sleep -Milliseconds 750 }
        Start-Sleep -Seconds 2
        try { $ol.Quit() } catch { }
    }
    return $a
}

$hechos = @(); $fallos = @()
if ($porCorreo) {
    try { $dest = EnviarCorreo $para $asunto $html; $hechos += "correo a $dest" }
    catch { $fallos += ("correo: " + $_.Exception.Message) }
}
if ($porWindows -or $fallos.Count) {
    try {
        $lineas = @($secciones | ForEach-Object {
            $tit = @($_.filas | Select-Object -First 2 | ForEach-Object { $_.titulo }) -join ", "
            $mas = if ($_.filas.Count -gt 2) { " y " + ($_.filas.Count - 2) + " más" } else { "" }
            $_.nombre + ": " + $tit + $mas })
        if ($fallos.Count) { $lineas = @("No pude enviar el correo. Revisa Ajustes > Avisos.") + $lineas }
        if ($lineas.Count -eq 0) { $lineas = @("Nada pendiente para estos días.") }
        AvisoWindows $asunto $lineas
        if ($porWindows) { $hechos += "aviso de Windows" }
    } catch { $fallos += ("Windows: " + $_.Exception.Message) }
}

$texto = $resumen
if ($hechos.Count) { $texto = "Enviado (" + ($hechos -join " y ") + "): " + $resumen }
if ($fallos.Count) { $texto = $texto + ". Falló " + ($fallos -join "; ") }
Anotar $texto ($fallos.Count -eq 0)
