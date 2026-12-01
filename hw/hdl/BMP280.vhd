----------------------------------------------------------------------------
--  % NAME        : BMP280.vhd %
--  % PROJECT     : Sensorhub %
--  % VERSION     : 1.0 %
--  % CREATED_BY  : Samy Gad %
--  % DATE_CREATED: 2026-12-01 %
--                                                                        --
--  DESCRIPTION:                                                          --
--  Module to communicate with the BMP280 air pressure sensor via I2C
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


----------------------------------------------------------------------------
-- ENTITY DECLARATION.
----------------------------------------------------------------------------

ENTITY BMP280 IS
  GENERIC(
    sysfreq : INTEGER := 50_000_000);
  PORT(
    clk : IN    STD_LOGIC;
    rst : IN    STD_LOGIC;
    -- I2C Master Interface
    data_load : IN    STD_LOGIC;
    addr_load : IN    STD_LOGIC;
    S         : OUT   STD_LOGIC;
    PnSr      : OUT   STD_LOGIC;
    busy      : IN    STD_LOGIC;
    Address   : OUT   STD_LOGIC_VECTOR(6 DOWNTO 0);
    w_amt     : OUT   STD_LOGIC_VECTOR(6 DOWNTO 0);
    r_amt     : OUT   STD_LOGIC_VECTOR(6 DOWNTO 0);
    data_i    : OUT   STD_LOGIC_VECTOR(7 DOWNTO 0);
    data_o    : IN    STD_LOGIC_VECTOR(7 DOWNTO 0);
    r_valid   : IN    STD_LOGIC);
END ENTITY;

----------------------------------------------------------------------------
-- ARCHITECTURE DECLARATION.
----------------------------------------------------------------------------

ARCHITECTURE rtl OF BMP280 IS

  --------------------------------------------------------------------------
  -- TYPES, RECORDS, INTERNAL SIGNALS, FSM, CONSTANTS DECLARATION.
  --------------------------------------------------------------------------
  -- Arrays to store read and write data in
  TYPE byte_array IS ARRAY(NATURAL RANGE <>) OF STD_LOGIC_VECTOR(7 DOWNTO 0);

  CO
  CONSTANT C_ADDRESS : STD_LOGIC_VECTOR(6 DOWNTO 0) := "1110110";

  CONSTANT i2c_data : byte_array(0 TO 6) :=
  (
    "11100000", -- E0 reset register
    "10110110", -- B6 reset word

    "11110101", -- F5 config register
    "01101000", -- set t_standby, IIR coefficient set to 4, SPI off

    "11110100", -- F4 cntrl_meas register
    "00100101", -- set OSRs 1 (16 Bit Data) and mode to forced (triggers 1 meassurement)

    "11110111"  -- F7 pressure lsb register, autoincrements to higher registers on reads 
  );
 
  CONSTANT C_CONFIG_END : INTEGER := 3;
  CONSTANT C_ST_MEAS_END : INTEGER := 5;
  CONSTANT C_RD_MEAS_END : INTEGER := 6;
  SIGNAL i2c_idx     : INTEGER RANGE 0 TO i2c_data'HIGH;
  SIGNAL config_done : STD_LOGIC;

  SIGNAL meas_done : STD_LOGIC;
  SIGNAL meas_started: STD_LOGIC;

  CONSTANT C_MEAS_CYCLES : INTEGER := (sysfreq/1000) * 50; 
  SIGNAL s_meas_cnt : INTEGER RANGE 0 TO C_MEAS_CYCLES; -- 50 ms counter

--------------------------------------------------------------------------
-- COMPONENTS DECLARATION
--------------------------------------------------------------------------


BEGIN  -- start of architecture --


  --------------------------------------------------------------------------
  -- COMPONENTS INSTANTIATION
  --------------------------------------------------------------------------


  --------------------------------------------------------------------------
  -- COMBINATIONAL LOGIC
  --------------------------------------------------------------------------

  --------------------------------------------------------------------------
  -- SEQUENTIAL LOGIC
  --------------------------------------------------------------------------
  data_i <= i2c_data(i2c_idx);

  config: PROCESS(clk, rst)
  BEGIN
    IF (rst = '1') THEN
      i2c_idx <= 0;
      S <= '1';
      config_done <= '0';
      meas_started <= '0';
    ELSIF (clk = '1' AND clk'event) THEN

      -- configures sensor once
      IF (config_done = '0') THEN
        IF (data_load = '1' AND i2c_idx < C_CONFIG_END) THEN
          i2c_idx <= i2c_idx + 1;
        END IF;
        IF (i2c_idx = C_CONFIG_END) THEN
          S <= '0';
          config_done <= '1';
        END IF;
      END IF;

      -- start measurement
      IF (config_done = '1') THEN
        IF (busy = '0') THEN
          S <= '1';
        ELSE
          S <= '0';
        END IF;
        IF (data_load = '1' AND i2c_idx < C_ST_MEAS_END) THEN
          i2c_idx <= i2c_idx + 1;
        END IF;
        IF (i2c_idx = C_ST_MEAS_END) THEN
          S <= '0';
          meas_started <= '1';
        END IF;
      END IF;
      
      -- set address pointer to first address in the sensor
      IF (meas_started = '1') THEN
        meas_started <= '0';
        IF (busy = '0') THEN
          S <= '1';
        ELSE
          S <= '0';
        END IF;
        IF (data_load = '1' AND i2c_idx < C_RD_MEAS_END) THEN 
          i2c_idx <= i2c_idx + 1;
        END IF;
        IF (i2c_idx = C_RD_MEAS_END) THEN 
          S <= '0';
          meas_done <= '1';
        END IF;
      -- 
      IF (meas_done = '1') THEN 

      END IF;
    END IF;
  END PROCESS;

  -- this process halts the device for 50 ms after the measurement was started
  -- to give the sensor time to collect the data
  wait_meas: PROCESS(clk, rst)
  BEGIN
    IF (rst = '1') THEN 
      s_meas_cnt <= 0;
    ELSIF (clk = '1' AND clk'event) THEN 
      IF (meas_started <= '1') THEN 
        s_meas_cnt <= s_meas_cnt + 1;
        IF (s_meas_cnt = C_MEAS_CYCLES - 1) THEN 
          meas_done <= '1';
          s_meas_cnt <= 0;
        END IF;
      END IF;
    END IF;
  END PROCESS;

--------------------------------------------------------------------------
-- OUTPUTS ASSIGNMENT
--------------------------------------------------------------------------


END ARCHITECTURE;
