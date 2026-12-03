# 用 arm-none-eabi 工具链把 src/hook/hook.s 汇编成 2 KiB 的钩子页
# 需要：arm-none-eabi-as / ld / objcopy / nm（xPack 或 ARM 官方 GNU Toolchain 均可）
# 用法：pwsh -File tools/build_hook.ps1 [-Prefix "arm-none-eabi-"] [-UpdatePatchPage]
#   -UpdatePatchPage  把结果补齐到 2048 B、开关字节清零后写回 patches/logo_bg_page.bin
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

$len = (Get-Item "$OutDir/hook.bin").Length
Write-Host "hook.bin = $len B（上限 2048，开关字节在 0x7FE）"
if ($len -gt 2046) { throw "钩子页超过 2046 B" }

if ($UpdatePatchPage) {
    $page = New-Object byte[] 2048
    [Array]::Copy([IO.File]::ReadAllBytes("$OutDir/hook.bin"), $page, $len)
    $page[0x7FE] = 0
    [IO.File]::WriteAllBytes("patches/logo_bg_page.bin", $page)
    Write-Host "已写回 patches/logo_bg_page.bin（开关字节 0x7FE = 0）"
}

& "${Prefix}nm" -n "$OutDir/hook.elf" | Select-String "logo_bg_hook|blend_rect|scroll_logo|draw_digits|cfill_logo|hline_solid"
