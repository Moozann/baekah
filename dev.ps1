#Requires -Version 5.1
<#
  aion2app 개발 서버 재시작 스크립트 (dev.bat 이 이 파일을 호출한다)

  사용법:
    dev.bat              기존 서버 종료 후 3000 포트로 재시작
    dev.bat 3001         포트 지정
    dev.bat clean        .next 캐시 삭제 후 재시작
    dev.bat stop         서버만 종료 (재시작 안 함)
    dev.bat killnode     남아있는 node.exe 전부 종료 후 재시작
    dev.bat nobrowser    브라우저 자동 실행 안 함
#>
[CmdletBinding()]
param(
    # $Args 는 PowerShell 예약 변수라 다른 이름을 쓴다
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]] $Options
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Root

# ---------- 인자 파싱 ----------
$Port      = 3000
$Clean     = $false
$StopOnly  = $false
$KillNode  = $false
$NoBrowser = $false

foreach ($a in $Options) {
    if ([string]::IsNullOrWhiteSpace($a)) { continue }
    switch -Regex ($a) {
        '^(?i)clean$'     { $Clean     = $true }
        '^(?i)stop$'      { $StopOnly  = $true }
        '^(?i)killnode$'  { $KillNode  = $true }
        '^(?i)nobrowser$' { $NoBrowser = $true }
        '^\d+$'           { $Port      = [int]$a }
        default {
            Write-Host "  [무시] 알 수 없는 인자: $a" -ForegroundColor DarkYellow
        }
    }
}

function Write-Step($text) {
    Write-Host ""
    Write-Host $text -ForegroundColor Cyan
}

function Stop-ProcessTree([int] $ProcessId) {
    # 자식부터 재귀적으로 종료해야 좀비 워커가 남지 않는다
    $children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$ProcessId" -ErrorAction SilentlyContinue)
    foreach ($c in $children) { Stop-ProcessTree ([int]$c.ProcessId) }
    try { Stop-Process -Id $ProcessId -Force -ErrorAction Stop } catch {}
}

# ---------- 1. 기존 서버 종료 ----------
Write-Step "[1/4] $Port 포트를 사용 중인 프로세스 확인..."

$killed = 0

$listeners = @()
try {
    $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction Stop |
                   Select-Object -ExpandProperty OwningProcess -Unique)
} catch {
    # Get-NetTCPConnection 이 없는 환경 대비 (netstat 폴백)
    $listeners = @(netstat -aon | Select-String -Pattern ":$Port\s+.*LISTENING" |
                   ForEach-Object { ($_ -split '\s+')[-1] } | Sort-Object -Unique)
}

foreach ($procId in $listeners) {
    if (-not $procId -or $procId -eq 0) { continue }
    $name = try { (Get-Process -Id $procId -ErrorAction Stop).ProcessName } catch { 'unknown' }
    Write-Host "      - PID $procId ($name) 종료"
    Stop-ProcessTree ([int]$procId)
    $killed++
}

# 포트를 안 잡고 있는 유령 프로세스까지 정리:
#  - 크래시 후 남은 next dev 워커
#  - 서버가 죽은 뒤에도 프롬프트만 띄우고 남아있는 이전 실행 창(cmd /k)
$rootPattern = [regex]::Escape($Root)
$devPattern  = [regex]::Escape("npm run dev -- --port $Port")
$ghosts = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
    $_.CommandLine -and (
        ($_.CommandLine -match 'next(\.js)?["'']?\s+dev' -and $_.CommandLine -match $rootPattern) -or
        $_.CommandLine -match $devPattern
    )
})
foreach ($g in $ghosts) {
    if ((Get-Process -Id $g.ProcessId -ErrorAction SilentlyContinue) -eq $null) { continue }
    Write-Host "      - PID $($g.ProcessId) ($($g.Name)) 잔여 프로세스 종료"
    Stop-ProcessTree ([int]$g.ProcessId)
    $killed++
}

if ($KillNode) {
    Write-Host "      - 남아있는 node.exe 전부 종료"
    Get-Process node -ErrorAction SilentlyContinue | ForEach-Object {
        try { Stop-Process -Id $_.Id -Force -ErrorAction Stop } catch {}
    }
    $killed++
}

if ($killed -eq 0) {
    Write-Host "      - 실행 중인 서버 없음"
} else {
    Start-Sleep -Seconds 2   # 포트가 완전히 풀릴 때까지 대기
}

if ($StopOnly) {
    Write-Host ""
    Write-Host "개발 서버를 종료했습니다." -ForegroundColor Green
    Write-Host ""
    exit 0
}

# ---------- 2. 캐시 / 의존성 ----------
Write-Step "[2/4] 캐시 정리..."
if ($Clean) {
    if (Test-Path ".next") {
        Remove-Item ".next" -Recurse -Force
        Write-Host "      - .next 삭제 완료"
    } else {
        Write-Host "      - .next 없음"
    }
} else {
    Write-Host "      - 건너뜀 (캐시를 지우려면: dev.bat clean)"
}

if (-not (Test-Path "node_modules")) {
    Write-Host "      - node_modules 가 없습니다. npm install 실행..."
    & npm install
    if ($LASTEXITCODE -ne 0) {
        Write-Host ""
        Write-Host "[오류] npm install 실패" -ForegroundColor Red
        exit 1
    }
}

# ---------- 3. 개발 서버 시작 ----------
Write-Step "[3/4] 개발 서버 시작 (별도 창)..."
$title = "aion2app dev :$Port"
$inner = "title $title && chcp 65001 >nul && npm run dev -- --port $Port"
Start-Process -FilePath "cmd.exe" -ArgumentList '/k', $inner -WorkingDirectory $Root | Out-Null
Write-Host "      - `"$title`" 창에서 실행 중"

# ---------- 4. 준비 대기 ----------
Write-Step "[4/4] 서버 응답 대기..."
$url     = "http://localhost:$Port/"
$timeout = 90
$ready   = $false

for ($i = 1; $i -le $timeout; $i++) {
    # 포트가 열렸는지 먼저 확인
    $open = $false
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        if ($client.ConnectAsync('127.0.0.1', $Port).Wait(500)) { $open = $client.Connected }
    } catch {} finally { $client.Dispose() }

    if ($open) {
        # 실제로 응답을 주는지 확인 (4xx/5xx 도 "떠 있음"으로 간주)
        try {
            Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 10 | Out-Null
            $ready = $true
        } catch [System.Net.WebException] {
            if ($_.Exception.Response) { $ready = $true }
        } catch {}
    }

    if ($ready) {
        Write-Host "      - 준비 완료 ($($i)초)" -ForegroundColor Green
        break
    }
    Start-Sleep -Seconds 1
}

if (-not $ready) {
    Write-Host ""
    Write-Host "[경고] ${timeout}초 안에 서버가 응답하지 않았습니다." -ForegroundColor Yellow
    Write-Host "       `"$title`" 창의 로그를 확인하세요."
    Write-Host ""
    exit 1
}

if (-not $NoBrowser) { Start-Process $url }

Write-Host ""
Write-Host "============================================================" -ForegroundColor DarkGray
Write-Host "  $url  실행 중" -ForegroundColor Green
Write-Host ""
Write-Host "  로그   : `"$title`" 창"
Write-Host "  종료   : 그 창에서 Ctrl+C  또는  dev.bat stop"
Write-Host "  재시작 : dev.bat  다시 실행"
Write-Host "============================================================" -ForegroundColor DarkGray
Write-Host ""
Start-Sleep -Seconds 2
exit 0
