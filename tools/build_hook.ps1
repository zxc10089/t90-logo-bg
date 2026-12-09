# 用 arm-none-eabi 工具链把 src/hook/hook.s 汇编成钩子页
# 需要：arm-none-eabi-as / ld / objcopy / nm（xPack 或 ARM 官方 GNU Toolchain 均可）
# 用法：pwsh -File tools/build_hook.ps1 [-Prefix "arm-none-eabi-"] [-UpdatePatchPage]
#   -UpdatePatchPage  把结果写回 patches/logo_bg_page.bin
#                     长度、代码落点、开关字节位置全部取自 patches/logo_bg.json + hook.ld
param(
    [string]$Prefix = "arm-none-eabi-",
    [string]$OutDir = "out",
    [switch]$UpdatePatchPage
)

$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force $OutDir | Out-Null

& "${Prefix}as" -mcpu=cortex-m4 -mthumb -o "$OutDir/hook.o" "src/hook/hook.s"
if ($LASTEXITCODE) { throw "as 失败" }

& "${Prefix}ld" -T "src/hook/hook.ld" -o "$OutDir/hook.elf" "$OutDir/hook.o"
if ($LASTEXITCODE) { throw "ld 失败" }

& "${Prefix}objcopy" -O binary "$OutDir/hook.elf" "$OutDir/hook.bin"
if ($LASTEXITCODE) { throw "objcopy 失败" }

$hook = [IO.File]::ReadAllBytes("$OutDir/hook.bin")
Write-Host "hook.bin = $($hook.Length) B"

if ($UpdatePatchPage) {
    $doc = Get-Content "patches/logo_bg.json" -Raw | ConvertFrom-Json
    $pageLen = [int]$doc.append.length
    $flagOff = [int]$doc.append.flag_offset
    $appAddr = [Convert]::ToInt32($doc.append.addr, 16)

    $ld = Get-Content "src/hook/hook.ld" -Raw
    if ($ld -notmatch 'ORIGIN\s*=\s*(0x[0-9A-Fa-f]+)') { throw "hook.ld 里找不到 ORIGIN" }
    $origin = [Convert]::ToInt32($matches[1], 16)

    $codeOff = $origin - $appAddr
    if ($codeOff -lt 0) { throw "钩子落点在追加区之前，检查 hook.ld 与补丁集是否同一版本" }
    if ($codeOff + $hook.Length -gt $pageLen) { throw "钩子代码超出补丁页长度" }
    if ($flagOff -lt $codeOff + $hook.Length) { throw "开关字节位置压在代码上" }

    $page = New-Object byte[] $pageLen
    [Array]::Copy($hook, 0, $page, $codeOff, $hook.Length)
    $page[$flagOff] = 0
    [IO.File]::WriteAllBytes("patches/logo_bg_page.bin", $page)
    Write-Host "已写回 patches/logo_bg_page.bin：$pageLen B，代码 @ +$codeOff，开关字节 @ +$flagOff"
}

& "${Prefix}nm" -n "$OutDir/hook.elf" | Select-String "logo_bg_hook|blend_rect|scroll_logo|draw_digits|cfill_logo|hline_solid"
