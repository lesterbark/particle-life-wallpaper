# Builds particle-wallpaper.exe (and build\sim.dll, which the tests load).
# -Bench N builds only build\bench.exe: never sleeps, exits after N frames.
param([int]$Bench, [string[]]$Def = @())
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
  $nasm = '..\binary-physics\tools\nasm\nasm-3.02\nasm.exe'      # else the one on PATH
  if (-not (Test-Path $nasm)) { $nasm = (Get-Command nasm).Source }
  $nasm = Resolve-Path $nasm
  $link = (Get-ChildItem 'C:\Program Files\Microsoft Visual Studio\2022\*\VC\Tools\MSVC\*\bin\Hostx64\x64\link.exe')[-1].FullName
  $libs = (Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\Lib\*\um\x64' -Directory)[-1].FullName
  $kit  = (Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\*\x64\rc.exe')[-1].DirectoryName
  $env:PATH = "$kit;$env:PATH"
  New-Item -ItemType Directory -Force build | Out-Null
  foreach ($s in 'vs_full','vs_tile','vs_blob','vs_bead','vs_same','ps_copy','ps_blob','ps_scene','ps_plain','ps_bead') {
    & "$kit\fxc.exe" /nologo /O3 /Qstrip_reflect /Qstrip_debug /T "$($s.Substring(0,2))_5_0" /E $s /Fo "build\$s.cso" src\shaders.hlsl | Out-Null
    if ($LASTEXITCODE) { throw "shader $s" }
  }
  & "$kit\rc.exe" /nologo /fo build\app.res src\app.rc; if ($LASTEXITCODE) { throw 'rc' }
  $sys = 'kernel32.lib','user32.lib','d3d11.lib','dxgi.lib','build\app.res','shell32.lib','advapi32.lib','gdi32.lib','dwmapi.lib'
  $opts = '/nologo','/entry:start','/subsystem:windows','/nodefaultlib','/manifest:embed','/manifestinput:src\app.manifest',"/libpath:$libs"
  if ($Bench) {
    & $nasm -f win64 "-DBENCH=$Bench" @Def -o build\bench.obj src\main.asm; if ($LASTEXITCODE) { throw 'nasm bench' }
    & $link @opts /out:build\bench.exe build\bench.obj @sys; if ($LASTEXITCODE) { throw 'link bench' }
    return
  }
  & $nasm -f win64 -o build\main.obj src\main.asm; if ($LASTEXITCODE) { throw 'nasm main' }
  & $nasm -f win64 -o build\sim.obj  src\settings.asm;  if ($LASTEXITCODE) { throw 'nasm sim' }
  & $link @opts /out:particle-wallpaper.exe build\main.obj @sys
  if ($LASTEXITCODE) { throw 'link exe (is it still running? Exit it from the tray)' }
  $exports = 'sim_init','sim_scatter','sim_apply','settings_load','settings_create','settings_same','settings_write_rules','settable','settable_end','screencb','s_count','s_types','s_radius','s_rep','s_attr','s_damp','s_dt','use_custom','custom','sim_step','sim_export','sim_new_rules','sim_walk','sim_snap_rules','sim_mark_tiles','sim_list_tiles','tilew','tileh','px','py','vx','vy','ty','cr','npart','rules','target','mouse_on','mouse_pos','mouse_vel','mouse_par','rng_state','c_lim','c_soft' |
    ForEach-Object { if ($_ -match '^(sim|settings)_') { "/export:$_" } else { "/export:$_,DATA" } }
  & $link /nologo /dll /noentry /nodefaultlib @exports "/libpath:$libs" /out:build\sim.dll build\sim.obj kernel32.lib
  if ($LASTEXITCODE) { throw 'link dll' }
  Get-Item particle-wallpaper.exe | Select-Object Name, Length
} finally { Pop-Location }
