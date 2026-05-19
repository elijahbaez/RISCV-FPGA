$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $PSScriptRoot
$SimDir  = Join-Path $RootDir "sim\phase0_vivado"
New-Item -ItemType Directory -Force -Path $SimDir | Out-Null

# Locate Vivado binary
$VivadoCandidates = @(
    "C:\AMDDesignTools\*\Vivado\bin\vivado.bat",
    "C:\AMDDesignTools\Vivado\*\bin\vivado.bat",
    "C:\Xilinx\Vivado\*\bin\vivado.bat",
    "C:\Xilinx\*\Vivado\bin\vivado.bat"
)

$VivadoBat = $null
foreach ($pattern in $VivadoCandidates) {
    $found = Get-Item $pattern -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) {
        $VivadoBat = $found.FullName
        break
    }
}

if (-not $VivadoBat) {
    Write-Error "Vivado not found in standard AMDDesignTools or Xilinx paths."
    exit 1
}

$VivadoBinDir = Split-Path -Parent $VivadoBat
$XvlogBat = Join-Path $VivadoBinDir "xvlog.bat"
$XelabBat = Join-Path $VivadoBinDir "xelab.bat"
$XsimBat  = Join-Path $VivadoBinDir "xsim.bat"

Write-Host "[INFO] Using Vivado: $VivadoBat"

# Create UVM + SVA smoke test
$SmokeSv = @'
`include "uvm_macros.svh"
module smoke_uvm;
  import uvm_pkg::*;

  logic clk = 1'b0;
  logic [3:0] cnt = 4'd0;

  initial forever #5 clk = ~clk;

  always_ff @(posedge clk) begin
    cnt <= cnt + 4'd1;
  end

  property p_inc;
    @(posedge clk) (cnt < 4'd15) |=> (cnt == $past(cnt) + 4'd1);
  endproperty
  assert property (p_inc);

  initial begin
    `uvm_info("SMOKE", "UVM + SVA xsim smoke test starting", UVM_LOW)
    repeat (4) @(posedge clk);
    #1;
    if (cnt !== 4'd4) $fatal(1, "Expected cnt==4, got %0d", cnt);
    `uvm_info("SMOKE", $sformatf("PASS: cnt=%0d", cnt), UVM_LOW)
    $finish;
  end
endmodule
'@
Set-Content -Path (Join-Path $SimDir "smoke_uvm.sv") -Value $SmokeSv -Encoding Ascii

$CheckPartTcl = @'
set part [get_parts xc7a35tcpg236-1]
if {$part eq ""} {
    puts "FAIL: Basys 3 part xc7a35tcpg236-1 not found!"
    exit 1
} else {
    puts "PASS: Artix-7 Basys 3 part available: $part"
}
exit 0
'@
Set-Content -Path (Join-Path $SimDir "check_part.tcl") -Value $CheckPartTcl -Encoding Ascii

Push-Location $SimDir
try {
    & $XvlogBat -sv -L uvm smoke_uvm.sv
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    & $XelabBat -L uvm smoke_uvm -s smoke_uvm_sim
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    & $XsimBat smoke_uvm_sim -runall
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    & $VivadoBat -mode batch -nojournal -nolog -source check_part.tcl
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
finally {
    Pop-Location
}

Write-Host "=== Phase 0 Vivado + xsim UVM/SVA + Artix-7 Checks PASSED ==="
