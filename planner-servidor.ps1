# =====================================================================
#  Planner - servidor local
#  Sirve el Planner en http://localhost y guarda directamente en esta
#  carpeta. No instala nada, no necesita permisos de administrador y
#  solo escucha en tu propio equipo.
#  No ejecutes este archivo a mano: usa "Iniciar Planner.bat".
# =====================================================================

param([switch]$SinNavegador)
$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

$Base     = Split-Path -Parent $PSCommandPath
$Html     = Join-Path $Base "Planner.html"
$LocalDir = Join-Path $env:LOCALAPPDATA "Planner"
if (-not (Test-Path $LocalDir)) { New-Item -ItemType Directory -Path $LocalDir -Force | Out-Null }
$MisDatos = Join-Path $LocalDir "mis-datos.json"
$Utf8     = New-Object System.Text.UTF8Encoding($false)

# --- resumen diario: una tarea programada de Windows, solo para este usuario ---
$TareaAvisos  = "Planner - resumen diario"
$ScriptAvisos = Join-Path $Base "planner-avisos.ps1"
$UltimoAvisos = Join-Path $LocalDir "avisos-ultimo.json"

function Leer([string]$ruta) {
    if (-not (Test-Path $ruta)) { return $null }
    try {
        $t = [IO.File]::ReadAllText($ruta, [Text.Encoding]::UTF8)
        return $t.TrimStart([char]0xFEFF)
    } catch { return $null }
}

function EsJson([string]$t) {
    if ([string]::IsNullOrWhiteSpace($t)) { return $false }
    $x = $t.Trim()
    return ($x.StartsWith("{") -and $x.EndsWith("}"))
}

function Responder($ctx, [int]$codigo, [string]$tipo, [string]$texto) {
    try {
        $bytes = $Utf8.GetBytes($texto)
        $ctx.Response.StatusCode      = $codigo
        $ctx.Response.ContentType     = $tipo
        $ctx.Response.ContentLength64 = $bytes.Length
        $ctx.Response.Headers.Add("Cache-Control", "no-store")
        $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    } catch { }
    try { $ctx.Response.OutputStream.Close() } catch { }
}

function ParamUrl($req, [string]$k) {
    # la query cruda en UTF-8 (QueryString decodifica en Latin-1)
    if ($req.Url.Query -match ('(?:\?|&)' + $k + '=([^&]*)')) { return [Uri]::UnescapeDataString($Matches[1].Replace('+', ' ')) }
    return $null
}

function JsonError([string]$m) { return '{"error":' + (ConvertTo-Json $m) + '}' }

function EstadoAvisos {
    $t = Get-ScheduledTask -TaskName $TareaAvisos -ErrorAction SilentlyContinue
    $o = [ordered]@{ activa = ($null -ne $t); hora = ""; dias = ""
        outlook = (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\OUTLOOK.EXE") }
    if ($t) {
        $tr = @($t.Triggers)[0]
        if ($tr -and $tr.StartBoundary) { $o.hora = ([datetime]$tr.StartBoundary).ToString("HH:mm") }
        $o.dias = if ($tr -and $tr.CimClass.CimClassName -like "*Weekly*") { "laborables" } else { "todos" }
    }
    $json = ConvertTo-Json $o -Compress
    $u = Leer $UltimoAvisos
    if (EsJson $u) { $json = $json.Substring(0, $json.Length - 1) + ',"ultimo":' + $u + '}' }
    return $json
}

function ActivarAvisos([string]$hora, [string]$dias) {
    $at = [datetime]::ParseExact($hora, "HH:mm", $null)
    $accion = New-ScheduledTaskAction -Execute "powershell.exe" `
        -Argument ('-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $ScriptAvisos + '"')
    if ($dias -eq "todos") { $disparo = New-ScheduledTaskTrigger -Daily -At $at }
    else { $disparo = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Monday, Tuesday, Wednesday, Thursday, Friday -At $at }
    # si el equipo estaba apagado a esa hora, se lanza al encenderlo
    $conf = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
    Register-ScheduledTask -TaskName $TareaAvisos -Action $accion -Trigger $disparo -Settings $conf -Force `
        -Description "Resumen diario del Planner (aviso de Windows y/o correo). Se cambia o se quita en Ajustes > Avisos del Planner." | Out-Null
}

if (-not (Test-Path $Html)) {
    Write-Host ""
    Write-Host "  No encuentro Planner.html en esta carpeta:" -ForegroundColor Red
    Write-Host "  $Base"
    Write-Host ""
    Read-Host "  Pulsa Enter para salir"
    exit 1
}

# --- abrir puerto ---
$listener = $null
$puerto   = 0
foreach ($p in 8777, 8778, 8779, 8780, 8781) {
    try {
        $l = New-Object System.Net.HttpListener
        $l.Prefixes.Add("http://localhost:$p/")
        $l.Start()
        $listener = $l
        $puerto   = $p
        break
    } catch { }
}
if ($puerto -eq 0) {
    Write-Host ""
    Write-Host "  No pude abrir ningun puerto (8777-8781)." -ForegroundColor Red
    Write-Host "  Quiza el Planner ya esta en marcha en otra ventana."
    Write-Host ""
    Read-Host "  Pulsa Enter para salir"
    exit 1
}

$url = "http://localhost:$puerto/"
Write-Host ""
Write-Host "  ============================================" -ForegroundColor DarkCyan
Write-Host "   PLANNER EN MARCHA" -ForegroundColor Cyan
Write-Host "  ============================================" -ForegroundColor DarkCyan
Write-Host ""
Write-Host "   Direccion : $url"
Write-Host "   Carpeta   : $Base"
Write-Host "   Mis datos : $MisDatos"
Write-Host ""
Write-Host "   Deja esta ventana abierta mientras uses el Planner." -ForegroundColor Yellow
Write-Host "   Para cerrarlo: cierra esta ventana." -ForegroundColor Yellow
Write-Host ""

if (-not $SinNavegador) { try { Start-Process $url } catch { Write-Host "   Abre tu navegador en $url" } }

# --- bucle de peticiones ---
while ($listener.IsListening) {
    $ctx = $null
    try {
        $ctx  = $listener.GetContext()
        $req  = $ctx.Request
        $ruta = $req.Url.AbsolutePath

        if ($ruta -eq "/" -or $ruta -eq "/Planner.html") {
            $t = Leer $Html
            if ($null -eq $t) { Responder $ctx 404 "text/plain; charset=utf-8" "No encuentro Planner.html" }
            else              { Responder $ctx 200 "text/html; charset=utf-8"  $t }
        }
        elseif ($ruta -eq "/api/estado") {
            $partes = New-Object System.Collections.ArrayList
            Get-ChildItem -Path $Base -Filter "tareas-*.json" -File -ErrorAction SilentlyContinue | ForEach-Object {
                $t = Leer $_.FullName
                if (EsJson $t) { [void]$partes.Add($t) }
            }
            $yo = Leer $MisDatos
            if (-not (EsJson $yo)) { $yo = "null" }
            $carpeta = $Base.Replace('\', '\\').Replace('"', '\"')
            $json = '{"servidor":true,"carpeta":"' + $carpeta + '","yo":' + $yo +
                    ',"equipo":[' + ($partes -join ',') + ']}'
            Responder $ctx 200 "application/json; charset=utf-8" $json
        }
        elseif ($ruta -eq "/api/mis-datos" -and $req.HttpMethod -eq "POST") {
            $sr = New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)
            $cuerpo = $sr.ReadToEnd(); $sr.Close()
            if (EsJson $cuerpo) {
                [IO.File]::WriteAllText($MisDatos, $cuerpo, $Utf8)
                Responder $ctx 200 "application/json; charset=utf-8" '{"ok":true}'
            } else {
                Responder $ctx 400 "application/json; charset=utf-8" '{"error":"cuerpo no valido"}'
            }
        }
        elseif ($ruta -eq "/api/publicar" -and $req.HttpMethod -eq "POST") {
            $id = $req.QueryString["id"]
            if ($id -notmatch '^[a-z0-9\-]{1,40}$') {
                Responder $ctx 400 "application/json; charset=utf-8" '{"error":"identificador no valido"}'
            } else {
                $sr = New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)
                $cuerpo = $sr.ReadToEnd(); $sr.Close()
                if (EsJson $cuerpo) {
                    [IO.File]::WriteAllText((Join-Path $Base "tareas-$id.json"), $cuerpo, $Utf8)
                    Responder $ctx 200 "application/json; charset=utf-8" '{"ok":true}'
                } else {
                    Responder $ctx 400 "application/json; charset=utf-8" '{"error":"cuerpo no valido"}'
                }
            }
        }
        elseif ($ruta -eq "/api/archivo" -and $req.HttpMethod -eq "POST") {
            # Archivos generados por el Planner (p. ej. el Excel espejo de la bitacora).
            # Solo nombres simples, dentro de esta carpeta, y solo .xlsx/.csv/.docx.
            # QueryString decodifica en Latin-1 y rompe los acentos: se lee la query cruda en UTF-8
            $nombre = $null
            if ($req.Url.Query -match '(?:\?|&)nombre=([^&]*)') { $nombre = [Uri]::UnescapeDataString($Matches[1].Replace('+', ' ')) }
            if ([string]::IsNullOrWhiteSpace($nombre) -or $nombre.Length -gt 120 -or
                $nombre -match '[\\/:*?"<>|]' -or $nombre -match '^\.' -or
                $nombre -notmatch '\.(xlsx|csv|docx)$') {
                Responder $ctx 400 "application/json; charset=utf-8" '{"error":"nombre no valido"}'
            } else {
                $ms = New-Object IO.MemoryStream
                $req.InputStream.CopyTo($ms)
                $bytes = $ms.ToArray(); $ms.Close()
                if ($bytes.Length -lt 1 -or $bytes.Length -gt 20MB) {
                    Responder $ctx 400 "application/json; charset=utf-8" '{"error":"contenido no valido"}'
                } else {
                    $destino = Join-Path $Base $nombre
                    $tmp = $destino + ".tmp"
                    [IO.File]::WriteAllBytes($tmp, $bytes)
                    Move-Item -Path $tmp -Destination $destino -Force
                    Responder $ctx 200 "application/json; charset=utf-8" ('{"ok":true,"bytes":' + $bytes.Length + '}')
                }
            }
        }
        elseif ($ruta -eq "/api/avisos/estado") {
            Responder $ctx 200 "application/json; charset=utf-8" (EstadoAvisos)
        }
        elseif ($ruta -eq "/api/avisos/activar" -and $req.HttpMethod -eq "POST") {
            $hora = ParamUrl $req "hora"; $dias = ParamUrl $req "dias"
            if ($hora -notmatch '^([01]\d|2[0-3]):[0-5]\d$' -or $dias -notmatch '^(laborables|todos)$') {
                Responder $ctx 400 "application/json; charset=utf-8" (JsonError "hora o dias no validos")
            } elseif (-not (Test-Path $ScriptAvisos)) {
                Responder $ctx 500 "application/json; charset=utf-8" (JsonError "falta planner-avisos.ps1 en la carpeta")
            } else {
                try { ActivarAvisos $hora $dias; Responder $ctx 200 "application/json; charset=utf-8" (EstadoAvisos) }
                catch { Responder $ctx 500 "application/json; charset=utf-8" (JsonError $_.Exception.Message) }
            }
        }
        elseif ($ruta -eq "/api/avisos/quitar" -and $req.HttpMethod -eq "POST") {
            try {
                if (Get-ScheduledTask -TaskName $TareaAvisos -ErrorAction SilentlyContinue) {
                    Unregister-ScheduledTask -TaskName $TareaAvisos -Confirm:$false
                }
                Responder $ctx 200 "application/json; charset=utf-8" (EstadoAvisos)
            } catch { Responder $ctx 500 "application/json; charset=utf-8" (JsonError $_.Exception.Message) }
        }
        elseif ($ruta -eq "/api/avisos/probar" -and $req.HttpMethod -eq "POST") {
            # se lanza aparte: con Outlook puede tardar y el servidor no debe quedarse esperando
            if (-not (Test-Path $ScriptAvisos)) {
                Responder $ctx 500 "application/json; charset=utf-8" (JsonError "falta planner-avisos.ps1 en la carpeta")
            } else {
                Start-Process -FilePath "powershell.exe" -WindowStyle Hidden `
                    -ArgumentList ('-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $ScriptAvisos + '" -Prueba')
                Responder $ctx 200 "application/json; charset=utf-8" '{"ok":true}'
            }
        }
        else {
            Responder $ctx 404 "text/plain; charset=utf-8" "no existe"
        }
    } catch {
        if ($null -ne $ctx) { Responder $ctx 500 "text/plain; charset=utf-8" "error interno" }
    }
}
