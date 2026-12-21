----------------------------------------------------------------------------
--  % NAME        : tb_BMP280.vhd %
--  % PROJECT     : Sensorhub %
--  % VERSION     : 1.0 %
--  % CREATED_BY  : Samy Gad %
--  % DATE_CREATED: 2026-12-01 %
--                                                                        --
--  DESCRIPTION:                                                          --
--  Testbench checking that the described transactions run as intended
--
--                                                                        --
----------------------------------------------------------------------------
--  REVISION HISTORY                                                      --
--                                                                        --
--  VERSION    DATE        SIGN      CHANGE DESCRIPTION                   --
--  ------- ----------  ----------   ------------------                   --
--  1.0     2026-12-01  Gamy   Initial version.
--                                                                        --


----------------------------------------------------------------------------
-- CONFIGURATION DECLARATION.
----------------------------------------------------------------------------

----------------------------------------------------------------------------
-- LIBRARY DECLARATION.
----------------------------------------------------------------------------

LIBRARY IEEE;
USE IEEE.STD_LOGIC_1164.ALL;
USE IEEE.NUMERIC_STD.ALL;

LIBRARY VUNIT_LIB;
  CONTEXT VUNIT_LIB.VUNIT_CONTEXT;

LIBRARY SRC_LIB;

LIBRARY TB_LIB;
USE TB_LIB.generic_procedures.ALL;

----------------------------------------------------------------------------
-- ENTITY DECLARATION.
----------------------------------------------------------------------------

ENTITY tb_BMP280 IS
  GENERIC(
    runner_cfg : STRING := runner_cfg_default);
END ENTITY;

----------------------------------------------------------------------------
-- ARCHITECTURE DECLARATION.
----------------------------------------------------------------------------

ARCHITECTURE tb OF tb_BMP280 IS

  --------------------------------------------------------------------------
  -- ALIASES DECLARATION.
  --------------------------------------------------------------------------

  --------------------------------------------------------------------------
  -- FUNCTIONS/PROCEDURES DECLARATION.
  --------------------------------------------------------------------------

  --------------------------------------------------------------------------
  -- COMPONENTS DECLARATION.
  --------------------------------------------------------------------------

  --------------------------------------------------------------------------
  -- TYPES, RECORDS, INTERNAL SIGNALS, FSM, CONSTANTS DECLARATION.
  --------------------------------------------------------------------------
  -- CONSTANTS DECLARATION --
  -- simulation constants
  CONSTANT C_CLK_PERIOD : TIME := 1 sec / 50_000_000;

  -- FSM DECLARATION --

  -- TYPES DECLARATION --
  TYPE byte_array IS ARRAY(NATURAL RANGE <>) OF STD_LOGIC_VECTOR(7 DOWNTO 0);
  -- INTERNAL SIGNALS DECLARATION --
  -- DUT interface
  SIGNAL clk       : STD_LOGIC := '0';
  SIGNAL rst       : STD_LOGIC := '1';
  SIGNAL meas_data : STD_LOGIC_VECTOR(31 DOWNTO 0);
  SIGNAL val_data  : STD_LOGIC;
  SIGNAL meas_started, config_done: STD_LOGIC;
  SIGNAL rd_sensor: std_logic := '0';
  SIGNAL m_done, m_req  : STD_LOGIC;
  SIGNAL m_grnt : STD_LOGIC := '0';
  -- Master interface
  SIGNAL data_load      : STD_LOGIC;
  SIGNAL S              : STD_LOGIC;
  SIGNAL Sr           : STD_LOGIC;
  SIGNAL busy           : STD_LOGIC;
  SIGNAL address        : STD_LOGIC_VECTOR(6 DOWNTO 0);
  SIGNAL r_amt, w_amt   : STD_LOGIC_VECTOR(6 DOWNTO 0);
  SIGNAL data_o, data_i : STD_LOGIC_VECTOR(7 DOWNTO 0);
  SIGNAL r_valid        : STD_LOGIC;
  SIGNAL sl_nack        : STD_LOGIC;
  -- test slave interface

  -- data that slave sends to master
  CONSTANT SL_W_BYTES : byte_array(15 DOWNTO 0) :=
  (
    x"FF",
    x"FE",
    x"FD",
    x"FC",
    x"FB",
    x"FA",
    x"F9",
    x"F8",
    x"F7",
    x"F6",
    x"F5",
    x"F4",
    x"A1",
    x"B2",
    x"C3",
    x"D4"
  );

  SIGNAL sl_w_idx : INTEGER RANGE 0 TO SL_W_BYTES'HIGH := 0; -- integer exactly the size of w_bytes length

  -- data that slave receives
  SIGNAL sl_r_bytes : byte_array(15 DOWNTO 0)              := (OTHERS => (OTHERS => '0'));
  SIGNAL sl_r_idx   : INTEGER RANGE 0 TO sl_r_bytes'LENGTH := 0; -- integer exactly the size of w_bytes length


  SIGNAL sl_req      : STD_LOGIC                    := '0';
  SIGNAL sl_w_data   : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');
  SIGNAL sl_data_val : STD_LOGIC;
  SIGNAL sl_r_data   : STD_LOGIC_VECTOR(7 DOWNTO 0);

  -- I²C Bus
  SIGNAL SDA, SCL : STD_LOGIC;

-- simulation signals


-- VUnit signals


BEGIN  -- start of architecture --

  --------------------------------------------------------------------------
  -- DUT INSTANTIATION.
  --------------------------------------------------------------------------

  bmp280_inst: ENTITY src_lib.bmp280
    GENERIC MAP (
      sysfreq => 50_000_000)

    PORT MAP(
      clk => clk,
      rst => rst,
      m_req => m_req,
      m_grnt => m_grnt,
      m_done => m_done,
      meas_data => meas_data,
      val_data => val_data,
      config_done => config_done,
      rd_sensor => rd_sensor, 
      rd_started => meas_started,
      data_load => data_load,
      s => S,
      sr => Sr,
      busy => busy,
      address => address,
      w_amt => w_amt,
      r_amt => r_amt,
      data_i => data_i,
      data_o => data_o,
      r_valid => r_valid);

  i2c_master_inst: ENTITY src_lib.i2c_master
    GENERIC MAP (
      sys_freq => 50_000_000,
      scl_freq => 200_000)

    PORT MAP(
      clk => clk,
      rst => rst,
      busy => busy,
      sl_nack => sl_nack,
      addr => address,
      sr => Sr,
      s => S,
      w_amt => w_amt,
      r_amt => r_amt,
      data_i => data_i,
      data_o => data_o,
      r_valid => r_valid,
      data_load => data_load,
      sda => SDA,
      scl => SCL);

  i2c_minion_inst: ENTITY tb_lib.i2c_minion
    GENERIC MAP (
      minion_addr => "1110111",
      use_input_debouncing => false,
      debouncing_wait_cycles => 0)

    PORT MAP(
      scl => SCL,
      sda => SDA,
      clk => clk,
      rst => rst,
      read_req => sl_req,
      data_to_master => sl_w_data,
      data_valid => sl_data_val,
      data_from_master => sl_r_data);

  --------------------------------------------------------------------------
  -- SIGNAL DEFINITION OF UNUSED OUTPUT PORTS AND FIXED SIGNALS.
  --------------------------------------------------------------------------

  SDA <= 'H'; -- Pull up
  SCL <= 'H'; -- Pull up
  --------------------------------------------------------------------------
  -- CLOCK AND RESET.
  --------------------------------------------------------------------------
  clk   <= NOT clk AFTER C_CLK_PERIOD / 2;

  --------------------------------------------------------------------------
  --------------------------------------------------------------------------
  -------------------------- TEST_RUNNER PROCESS ---------------------------
  --------------------------------------------------------------------------
  --------------------------------------------------------------------------

  -- test_runner_watchdog(runner, 100 ms);
  test_runner: PROCESS
  -- VARIABLE DECLARATION.
  -- FUNCTIONS/PROCEDURES DECLARATION.
  BEGIN
    -- setup VUnit
    test_runner_setup(runner, runner_cfg);
    -- tests are not cancelled after they fail one check
    set_stop_level(failure);
    -- enable logging for passing checks
    show(get_logger(default_checker), display_handler, pass);
    reset_dut(rst, clk);

    test_cases_loop : WHILE test_suite LOOP

      ----------------------------------------------------------------------
      -- TEST CASE DESCRIPTION:
      --
      -- Expected Result:
      --
      ----------------------------------------------------------------------
      IF run("first_test_case") THEN
        info("--------------------------------------------------------------------------------");
        info("TEST CASE: Test_transaction");
        info("--------------------------------------------------------------------------------");
        WAIT UNTIL rst = '0';
        IF (m_req = '1') THEN 
          m_grnt <= '1';
        END IF;
        WAIT UNTIL config_done = '1' AND m_done = '1';
        m_grnt <= '0';
        wait FOR 1 ps;
        rd_sensor <= '1';
        IF (m_req = '1') THEN 
          m_grnt <= '1';
        END IF;
        wait UNTIL meas_started = '1';
        rd_sensor <= '0';
        WAIT UNTIL val_data = '1' AND m_done = '1';
        m_grnt <= '0';
        check_equal(sl_r_bytes(0), std_logic_vector'("11100000"), result("Expected E0 Register"));
        check_equal(sl_r_bytes(1), std_logic_vector'("10110110"), result("Expected B6"));

        check_equal(sl_r_bytes(2), std_logic_vector'("11110101"), result("Expected F5 Register"));
        check_equal(sl_r_bytes(3), std_logic_vector'("01101000"), result("Expected 01101000"));

        check_equal(sl_r_bytes(4), std_logic_vector'("11110100"), result("Expected F4 Register"));
        check_equal(sl_r_bytes(5), std_logic_vector'("00100101"), result("Expected 00100101"));

        check_equal(sl_r_bytes(6), std_logic_vector'("11110111"), result("Expected F7 Register"));

        check_equal(sl_r_idx, 7, "r_valid pulses");
        check_equal(sl_w_idx, 6, "Expected slave to write no more than 6 bytes");

        check_equal(meas_data, std_logic_vector'(x"D4" & x"C3" & x"A1" & x"F4"), result("Expected xD4 xC3 xA1 xF4 because byte 3 and 6 are discarded"));
        info("===== TEST CASE FINISHED =====");
      END IF; -- for test_suite

    END LOOP test_cases_loop;

    WAIT FOR 20 ns;
    test_runner_cleanup(runner); -- end of simulation
  END PROCESS;

  --------------------------------------------------------------------------
  -- MONITOR PROCESSES AND CONCURRENT CHECKS.
  --------------------------------------------------------------------------

  -- concurrently put data on slave
  sl_w_data <= SL_W_BYTES(sl_w_idx);

  -- This process controls the extern write register for the slave
  -- to write data to the master
  sl_write_proc: PROCESS(clk, rst)
  BEGIN
    IF (rst = '1') THEN
      sl_w_idx <= 0;
    ELSIF (clk = '1' AND clk'event) THEN
      IF (sl_req = '1' AND sl_w_idx < SL_W_BYTES'HIGH) THEN
        sl_w_idx <= sl_w_idx + 1;
      END IF;
    END IF;
  END PROCESS;

  -- This process controls the external read register for the slave
  -- to monitor its data reception during transactions
  sl_read_proc: PROCESS(clk, rst)
  BEGIN
    IF (rst = '1') THEN
      sl_r_idx <= 0;
      sl_r_bytes <= (OTHERS => (OTHERS => '0'));
    ELSIF (clk = '1' AND clk'event) THEN
      IF (sl_data_val = '1' AND sl_r_idx < sl_r_bytes'LENGTH) THEN
        sl_r_bytes(sl_r_idx) <= sl_r_data;
        sl_r_idx <= sl_r_idx + 1;
      END IF;
    END IF;
  END PROCESS;

END ARCHITECTURE;
