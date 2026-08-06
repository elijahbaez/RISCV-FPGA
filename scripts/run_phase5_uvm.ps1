param(
    [int[]]$Seeds = @(2026, 777, 1337),
    [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $PSScriptRoot
$SimDir  = Join-Path $RootDir "sim\phase5_uvm"
New-Item -ItemType Directory -Force -Path $SimDir | Out-Null

$VivadoBinDir = "C:\AMDDesignTools\2026.2\Vivado\bin"
$XvlogBat = Join-Path $VivadoBinDir "xvlog.bat"
$XelabBat = Join-Path $VivadoBinDir "xelab.bat"
$XsimBat  = Join-Path $VivadoBinDir "xsim.bat"

$SrcFiles = @(
    "rtl/rv32_pkg.sv",
    "rtl/dram.sv",
    "rtl/pc_reg.sv",
    "rtl/imm_gen.sv",
    "rtl/regfile.sv",
    "rtl/alu.sv",
    "rtl/control_unit.sv",
    "rtl/hazard_unit.sv",
    "rtl/mul_unit.sv",
    "rtl/mac4_unit.sv",
    "rtl/csr_unit.sv",
    "rtl/rv32im_pipe_core.sv",
    "rtl/spi_slave.sv",
    "tb/sva/rv32_assertions.sv",
    "tb/uvm/rv32_uvm_if.sv",
    "tb/uvm/rv32_uvm_pkg.sv",
    "tb/uvm/rv32_uvm_tb_top.sv"
) | ForEach-Object { Join-Path $RootDir $_ }

Push-Location $SimDir
try {
    if (-not $SkipBuild) {
        Write-Host "=== Compiling Phase 5 UVM + SVA (Vivado xvlog) ==="
        $UvmInc = Join-Path $RootDir "tb\uvm"
        & $XvlogBat -sv -L uvm -i $UvmInc @SrcFiles
        if ($LASTEXITCODE -ne 0) { throw "xvlog compilation failed" }

        Write-Host "=== Elaborating UVM + SVA Testbench (Vivado xelab) ==="
        & $XelabBat --relax --mt 2 -L uvm -debug typical rv32_uvm_tb_top -s rv32_uvm_sim
        if ($LASTEXITCODE -ne 0) { throw "xelab elaboration failed" }
    }

    $SimTcl = Join-Path $SimDir "run_uvm.tcl"
    Set-Content -Path $SimTcl -Value "run all`nquit"

    foreach ($seed in $Seeds) {
        $LogFile = "xsim_seed_$seed.log"
        Write-Host "=== Running Phase 5 UVM Regression (Seed=$seed) ==="
        & $XsimBat rv32_uvm_sim -sv_seed $seed -tclbatch run_uvm.tcl -log $LogFile
        if ($LASTEXITCODE -ne 0) { throw "xsim UVM simulation failed on seed $seed" }
        $logText = Get-Content $LogFile -Raw
        if ($logText -match "FATAL_ERROR|UVM_ERROR\s*:\s*[1-9]|UVM_FATAL\s*:\s*[1-9]" -or $logText -notmatch "mismatches=0") {
            throw "UVM regression failed or hit FATAL_ERROR on seed $seed (see $LogFile)"
        }
    }
}
finally {
    Pop-Location
}
