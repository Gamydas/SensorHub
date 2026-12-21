from pathlib import Path
from vunit import VUnit

# ROOT
ROOT = Path(__file__).resolve().parent
# Sources path for DUT
DUT_PATH = ROOT  
# Sources path for TB
TEST_PATH = ROOT / "tb"

# create VUnit instance
VU = VUnit.from_argv()
VU.add_vhdl_builtins()
VU.enable_location_preprocessing(additional_subprograms=[])

# create design library
src_lib = VU.add_library("src_lib")
# add design source files to design_lib
src_lib.add_source_files([DUT_PATH / "*.vhd"])
src_lib.add_source_files([ROOT / "i2c" / "*.vhd"])
 
# create testbench library
tb_lib = VU.add_library("tb_lib")
# add testbench source files to tb_lib
tb_lib.add_source_files([TEST_PATH / "*.vhd"])

BMP280_tb = tb_lib.test_bench("tb_bmp280")

# timing constraints in nanoseconds to avoid remain in integers
BMP280_tb.add_config(name="Standard")
# So we see all internal signals
BMP280_tb.set_sim_option("modelsim.vsim_flags", ["-voptargs=+acc"])



for tb in tb_lib.get_test_benches():
  tb.set_sim_option("modelsim.init_file.gui", str(ROOT) + "/waves/" + tb.name + "_wave.do")
  tb.set_sim_option("modelsim.init_files.after_load", ["dump.do"])
VU.main()


