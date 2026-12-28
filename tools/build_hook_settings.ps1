# 用 arm-none-eabi 工具链构建「功能增强版」整张补丁页（0x0801E89C..0x0801F000，1,892 B）
# 需要：arm-none-eabi-as / ld / objcopy / nm（xPack 或 ARM 官方 GNU Toolchain 均可）
# 用法：pwsh -File tools/build_hook_settings.ps1 [-Prefix "arm-none-eabi-"] [-UpdatePatchPage]
#   -Prefix           工具链前缀（或带路径的前缀，如 "D:\xpack\bin\arm-none-eabi-"）
#   -UpdatePatchPage  把结果写回 patches/settings_bg_page.bin（并校验 sha256 与补丁集一致）
param(
    [string]$Prefix = "arm-none-eabi-",
    [string]$OutDir = "out",
    [switch]$UpdatePatchPage
)

$ErrorActionPreference = "Stop"
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$srcDir = Join-Path $repoRoot "src\hook_settings"
$outAbs = if ([IO.Path]::IsPathRooted($OutDir)) { $OutDir } else { Join-Path $repoRoot $OutDir }
New-Item -ItemType Directory -Force $outAbs | Out-Null

Push-Location $srcDir
try {
    # hook.s 与 settings.s 由 settings.s 里的 .incbin "icon_bg_2bpp.bin" 依赖当前目录 = src/hook_settings
    & "${Prefix}as" -mcpu=cortex-m4 -mthumb -o "$outAbs\hook.o" hook.s
    if ($LASTEXITCODE) { throw "as hook.s 失败" }
    & "${Prefix}as" -mcpu=cortex-m3 -mthumb -o "$outAbs\settings.o" settings.s
    if ($LASTEXITCODE) { throw "as settings.s 失败" }
} finally {
    Pop-Location
}

& "${Prefix}ld" -T "$srcDir\hook.ld" -o "$outAbs\hook_settings.elf" "$outAbs\hook.o" "$outAbs\settings.o" --no-warn-rwx-segments
if ($LASTEXITCODE) { throw "ld 失败" }

& "${Prefix}objcopy" -O binary "$outAbs\hook_settings.elf" "$outAbs\hook_settings.bin"
if ($LASTEXITCODE) { throw "objcopy 失败" }

$page = [IO.File]::ReadAllBytes("$outAbs\hook_settings.bin")
$md5 = ([BitConverter]::ToString([Security.Cryptography.MD5]::Create().ComputeHash($page)) -replace '-', '').ToLower()
Write-Host "hook_settings.bin = $($page.Length) B  md5 $md5"
if ($page.Length -ne 1892) { throw "补丁页长度应为 1892 B，实际 $($page.Length) B" }
if ($md5 -ne "970522442476737f2d486838de79b485") { throw "补丁页 md5 与成品不一致：$md5" }

if ($UpdatePatchPage) {
    $pagePath = Join-Path $repoRoot "patches\settings_bg_page.bin"
    [IO.File]::WriteAllBytes($pagePath, $page)
    $doc = Get-Content (Join-Path $repoRoot "patches\settings_bg.json") -Raw -Encoding UTF8 | ConvertFrom-Json
    $sha = ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($page)) -replace '-', '').ToLower()
    if ($sha -ne $doc.append.sha256) { throw "已写入补丁页，但 sha256 与 settings_bg.json 记录不一致" }
    Write-Host "已写回 patches/settings_bg_page.bin（$($page.Length) B，sha256 校验通过）"
}

& "${Prefix}nm" -n "$outAbs\hook_settings.elf" | Select-String "logo_bg_hook|init_hook|label_hook|toggle|a0wrap|seed_tramp|bg_label|wrap_icon|hline_stock_stub"
