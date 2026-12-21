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
    clk          : IN    STD_LOGIC;
    rst          : IN    STD_LOGIC;
    m_req        : OUT   STD_LOGIC; -- signal to request usage of master
    m_grnt       : IN    STD_LOGIC; -- signals usage of master was granted
    m_done       : OUT   STD_LOGIC; -- signals master is no longer needed
    meas_data    : OUT   STD_LOGIC_VECTOR(39 DOWNTO 0);
    val_data     : OUT   STD_LOGIC;
    config_done  : OUT   STD_LOGIC; -- signals overlying logic the sensor is configured
    rd_sensor    : IN    STD_LOGIC; -- hold this high until rd_started goes high
    rd_started   : OUT   STD_LOGIC; -- complement to above port, this signals measurement was started

    -- I2C Master Interface
    data_load    : IN    STD_LOGIC;
    S            : OUT   STD_LOGIC;
    Sr           : OUT   STD_LOGIC;
    busy         : IN    STD_LOGIC;
    Address      : OUT   STD_LOGIC_VECTOR(6 DOWNTO 0);
    w_amt        : OUT   STD_LOGIC_VECTOR(6 DOWNTO 0);
    r_amt        : OUT   STD_LOGIC_VECTOR(6 DOWNTO 0);
    data_i       : OUT   STD_LOGIC_VECTOR(7 DOWNTO 0);
    data_o       : IN    STD_LOGIC_VECTOR(7 DOWNTO 0);
    r_valid      : IN    STD_LOGIC);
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

  TYPE fsm IS (wait_config, config1, config2,
               wait_req, start_meas1, start_meas2,
               wait_meas, read_meas1, read_meas2);
  SIGNAL state, next_state : fsm;

  CONSTANT C_ADDRESS : STD_LOGIC_VECTOR(6 DOWNTO 0) := "1110110";

  CONSTANT i2c_rom : byte_array(0 TO 6) :=
  (
    x"E0",  -- reset register
    x"B6",  -- reset word

    x"F5",  -- config register
    x"68",  -- set t_standby, IIR coefficient set to 4, SPI off

    x"F4",  -- ctrl_meas register
    x"25",  -- set OSRs 1 (16 Bit Data) and mode to forced (triggers 1 measurement)

    x"F7"   -- pressure msb register, autoincrements to higher registers on reads
  );

  SIGNAL reg_rd_data : byte_array(0 TO 5);
  SIGNAL p_r_idx     : INTEGER RANGE 0 TO reg_rd_data'HIGH + 1;

  CONSTANT C_CONFIG_END : INTEGER := 3;
  CONSTANT C_MEAS_START : INTEGER := 4;
  CONSTANT C_MEAS_END   : INTEGER := 5;
  CONSTANT C_DATA_PTR   : INTEGER := 6;

  SIGNAL p_i2c_idx : INTEGER RANGE 0 TO i2c_rom'HIGH;

  SIGNAL   meas_done     : STD_LOGIC;
  CONSTANT C_MEAS_CYCLES : INTEGER := (sysfreq / 1000) * 50;
  SIGNAL   cnt_meas      : INTEGER RANGE 0 TO C_MEAS_CYCLES;

  --------------------------------------------------------------------------
  -- COMPONENTS DECLARATION
  --------------------------------------------------------------------------

BEGIN  -- start of architecture --


  --------------------------------------------------------------------------
  -- COMPONENTS INSTANTIATION
  --------------------------------------------------------------------------

  Address <= C_ADDRESS;
  Sr      <= '1'; -- pointer write and data read as one transaction
  --------------------------------------------------------------------------
  -- COMBINATIONAL LOGIC
  --------------------------------------------------------------------------

  data_i <= i2c_rom(p_i2c_idx);

  --------------------------------------------------------------------------
  -- SEQUENTIAL LOGIC
  --------------------------------------------------------------------------

  -- Input Net of the State machine, decides state transitions
  -- ALSO handles starting transactions via S and w/r_amt, not a clean separation of
  -- Input and Output net, but improves readability greatly without impacting function at all
  in_net: PROCESS(all)
  BEGIN
    next_state <= state; -- default assignment
    S <= '0';
    r_amt <= (OTHERS => '0');
    w_amt <= (OTHERS => '0');
    CASE state IS
      WHEN wait_config =>

        IF (m_grnt = '1') THEN
          next_state <= config1;
        END IF;

      WHEN config1 =>

        -- master access was granted to enter this state
        -- write reset and config sequence
        S <= '1';
        w_amt <= std_logic_vector(to_unsigned(4, w_amt'LENGTH));
        next_state <= config2;

      WHEN config2 =>
        w_amt <= std_logic_vector(to_unsigned(4, w_amt'LENGTH));

        IF (config_done = '1') THEN
          next_state <= wait_req;
        END IF;

      WHEN wait_req =>

        IF (rd_sensor = '1' AND m_grnt = '1') THEN
          next_state <= start_meas1;
        END IF;

      WHEN start_meas1 =>

        -- write ctrl_meas, starts forced mode measurement
        S <= '1';
        w_amt <= std_logic_vector(to_unsigned(2, w_amt'LENGTH));
        next_state <= start_meas2; -- started transaction

      WHEN start_meas2 =>
        w_amt <= std_logic_vector(to_unsigned(2, w_amt'LENGTH));

        -- ctrl_meas was written to slave
        IF (rd_started = '1') THEN
          next_state <= wait_meas;
        END IF;

      WHEN wait_meas =>

        -- waited 50 ms
        IF (meas_done = '1' AND m_grnt = '1') THEN
          next_state <= read_meas1;
        END IF;

      WHEN read_meas1 =>

        -- write register pointer, repeated start, read 6 bytes
        S <= '1';
        w_amt <= std_logic_vector(to_unsigned(1, w_amt'LENGTH));
        r_amt <= std_logic_vector(to_unsigned(6, r_amt'LENGTH));
        next_state <= read_meas2;

      WHEN read_meas2 =>
        w_amt <= std_logic_vector(to_unsigned(1, w_amt'LENGTH));
        r_amt <= std_logic_vector(to_unsigned(6, r_amt'LENGTH));

        IF (val_data = '1') THEN
          next_state <= wait_req;
        END IF;

      WHEN OTHERS => NULL;
    END CASE;
  END PROCESS;

  -- state memory, stores current state
  mem: PROCESS(all)
  BEGIN
    IF (rst = '1') THEN
      state <= wait_config;
    ELSIF (clk = '1' AND clk'event) THEN
      state <= next_state;
    END IF;
  END PROCESS;


  -- output net, handles all combinatoric outputs
  out_net: PROCESS(all)
  BEGIN
    m_req <= '0';
    m_done <= '0';
    CASE state IS
      WHEN wait_config =>

        IF (m_grnt = '0') THEN
          m_req <= '1';
        END IF;

      WHEN config2 =>

        -- configuration written, give up master
        IF (config_done = '1') THEN
          m_done <= '1';
        END IF;

      WHEN wait_req =>

        IF (rd_sensor = '1') THEN
          IF (m_grnt = '0') THEN
            m_req <= '1';
          END IF;
        END IF;

      WHEN start_meas2 =>

        -- transaction finished, give up master during waiting time
        IF (rd_started = '1') THEN
          m_done <= '1';
        END IF;

      WHEN wait_meas =>

        -- measurement is done, request master
        IF (meas_done = '1' AND m_grnt = '0') THEN
          m_req <= '1';
        END IF;

      WHEN read_meas2 =>

        IF (val_data = '1') THEN
          m_done <= '1'; -- give up master
        END IF;

      WHEN OTHERS => NULL;
    END CASE;
  END PROCESS;

  -- output net register, handles all outgoing registered signals
  out_reg: PROCESS(all)
  BEGIN
    IF (rst = '1') THEN
      reg_rd_data <= (OTHERS => (OTHERS => '0'));
      meas_data <= (OTHERS => '0');
      val_data <= '0';
      p_r_idx <= 0;
      p_i2c_idx <= 0;
      config_done <= '0';
      rd_started <= '0';

    ELSIF clk = '1' AND clk'event THEN
      CASE state IS
        WHEN config2 =>

          -- config sequence includes 4 bytes
          IF (data_load = '1' AND p_i2c_idx < C_CONFIG_END) THEN
            p_i2c_idx <= p_i2c_idx + 1;
          END IF;
          IF (p_i2c_idx = C_CONFIG_END AND data_load = '1') THEN
            p_i2c_idx <= C_MEAS_START;
            config_done <= '1';
          END IF;

        WHEN start_meas2 =>

          -- reset the valid flag indicating data is no longer safe to read
          val_data <= '0';
          -- trigger sequence includes 2 bytes
          IF (data_load = '1' AND p_i2c_idx < C_MEAS_END) THEN
            p_i2c_idx <= p_i2c_idx + 1;
          END IF;
          IF (p_i2c_idx = C_MEAS_END AND data_load = '1') THEN
            -- point to register pointer for the following read
            p_i2c_idx <= C_DATA_PTR;
            rd_started <= '1';
          END IF;

        WHEN wait_meas =>
          rd_started <= '0';

        WHEN read_meas2 =>

          -- register pointer written, reset index pointer for next measurement
          IF (data_load = '1') THEN
            p_i2c_idx <= C_MEAS_START;
          END IF;

          -- read bytes
          IF (r_valid = '1' AND p_r_idx <= reg_rd_data'HIGH) THEN
            reg_rd_data(p_r_idx) <= data_o;
            p_r_idx <= p_r_idx + 1;
          END IF;
          IF (p_r_idx = reg_rd_data'HIGH + 1) THEN
            -- index 2 and 5 skipped, xlsb registers are empty on the set resolution
            meas_data(39 DOWNTO 32) <= reg_rd_data(0);              -- pressure msb
            meas_data(31 DOWNTO 24) <= reg_rd_data(1);              -- pressure lsb
            meas_data(23 DOWNTO 20) <= reg_rd_data(2)(7 DOWNTO 4);  -- pressure xlsb
            meas_data(19 DOWNTO 12) <= reg_rd_data(3);              -- temp msb
            meas_data(11 DOWNTO 4)  <= reg_rd_data(4);              -- temp lsb
            meas_data(3 DOWNTO 0)   <= reg_rd_data(5)(7 DOWNTO 4);  -- temp xlsb

            val_data <= '1'; -- set val data, its reset on the next meas start
            p_r_idx <= 0;
          END IF;

        WHEN OTHERS => NULL;
      END CASE;
    END IF;
  END PROCESS;
  --------------------------------------------------------------------------
  -- Timers
  --------------------------------------------------------------------------
  -- this process halts the device for 50 ms after the measurement was started
  -- to give the sensor time to collect the data
  -- meas_done stays high until wait_meas is left
  wait_50ms: PROCESS(clk, rst)
  BEGIN
    IF (rst = '1') THEN
      cnt_meas <= 0;
      meas_done <= '0';
    ELSIF (clk = '1' AND clk'event) THEN
      IF (state = wait_meas) THEN
        IF (cnt_meas = C_MEAS_CYCLES - 1) THEN
          meas_done <= '1';
        ELSE
          cnt_meas <= cnt_meas + 1;
        END IF;
      ELSE
        cnt_meas <= 0;
        meas_done <= '0';
      END IF;
    END IF;
  END PROCESS;
END ARCHITECTURE;
