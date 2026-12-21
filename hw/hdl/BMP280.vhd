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
    meas_data    : OUT   STD_LOGIC_VECTOR(31 DOWNTO 0);
    val_data     : OUT   STD_LOGIC;
    config_done  : OUT   STD_LOGIC; -- signals overlying logic the sensor is configured
    rd_sensor    : IN    STD_LOGIC; -- hold this high until meas_started goes high
    rd_started   : OUT   STD_LOGIC; -- complement to above port, this signals measurement was started

    -- I2C Master Interface
    data_load : IN    STD_LOGIC;
    S         : OUT   STD_LOGIC;
    Sr        : OUT   STD_LOGIC;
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
  
  TYPE fsm IS (config, wait_req, start_meas, wait_meas, read_meas);
  SIGNAL state, next_state : fsm;
  
  CONSTANT C_ADDRESS : STD_LOGIC_VECTOR(6 DOWNTO 0) := "1110110";

  CONSTANT i2c_data : byte_array(0 TO 6) :=
  (
    "11100000", -- E0 reset register
    "10110110", -- B6 reset word

    "11110101", -- F5 config register
    "01101000", -- set t_standby, IIR coefficient set to 4, SPI off

    "11110100", -- F4 cntrl_meas register
    "00100101", -- set OSRs 1 (16 Bit Data) and mode to forced (triggers 1 meassurement)

    --"11010000"  -- chip id for debugging
    "11110111" -- F7 pressure lsb register, autoincrements to higher registers on reads
  );

  SIGNAL rd_data : byte_array(0 TO 5);
  SIGNAL r_idx   : INTEGER RANGE 0 TO rd_data'HIGH;

  CONSTANT C_CONFIG_END  : INTEGER := 3;
  CONSTANT C_MEAS_START  : INTEGER := 4;
  CONSTANT C_MEAS_END    : INTEGER := 6;
  SIGNAL   i2c_idx       : INTEGER RANGE 0 TO i2c_data'HIGH;

  SIGNAL   meas_done     : STD_LOGIC;
  CONSTANT C_MEAS_CYCLES : INTEGER := (sysfreq / 1000) * 50;
  SIGNAL   s_meas_cnt    : INTEGER RANGE 0 TO C_MEAS_CYCLES; -- 50 ms counter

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
  Address <= C_ADDRESS;
  Sr <= '0';
  --------------------------------------------------------------------------
  -- SEQUENTIAL LOGIC
  --------------------------------------------------------------------------
  data_i <= i2c_data(i2c_idx);

  in_net: PROCESS(state, config_done, m_grnt, rd_sensor, rd_started, meas_done, val_data)
  BEGIN
    next_state <= state; -- default assignment 
    CASE state IS
      when config => 
        IF (config_done = '1') THEN 
          -- give up master
          next_state <= wait_req;
        END IF; 
      
      WHEN wait_req => 
      
        IF (rd_sensor = '1' AND m_grnt = '1') THEN
          next_state <= start_meas;
        END IF;
      
      WHEN start_meas =>  
      
        IF (rd_started = '1') THEN 
          next_state <= wait_meas;
        END IF; 
      
      WHEN wait_meas => 
       
        -- transition is linked to the writing of the first register pointer
        -- in out_reg
        IF (rd_started = '0') THEN 
          next_state <= read_meas;
        END IF;
      WHEN read_meas => 
        
        IF (val_data = '1') THEN 
          next_state <= wait_req;
        END IF;
      WHEN OTHERS => NULL;
    END CASE;
  END PROCESS;

  mem: PROCESS(clk, rst)
  BEGIN 
    IF (rst = '1') THEN 
      state <= config;
    ELSIF (clk = '1' AND clk'event) THEN 
      state <= next_state;
    END IF;
  END PROCESS;


  out_net: PROCESS(state, m_grnt, config_done, busy, rd_sensor, rd_started, val_data, meas_done)
  BEGIN
    S <= '0';
    m_req <= '0';
    m_done <= '0';

    CASE state is 
      when config => 

        -- check if acces was granted
        IF (m_grnt = '0') THEN 
          m_req <= '1';
        -- access to master granted
        ELSIF (m_grnt = '1' AND config_done = '0' AND busy = '0') THEN 
          m_req <= '0'; 
          S <= '1';

        -- give up master access
        ELSIF (config_done = '1') THEN 
          m_done <= '1';
          S <= '0'; -- config_done signals master has finished this transaction and is sending STOP
        END IF;

      WHEN wait_req => 

        IF (rd_sensor = '1') THEN 
          IF (m_grnt = '0') THEN 
            m_req <= '1';
          ELSIF (m_grnt = '1') THEN 
            m_req <= '0';
          END IF;
        END IF;

      -- can only access this if m_grnt is given so its not checked again
      WHEN start_meas =>
        IF (rd_started = '0') THEN 
          S <= '1';
          -- start forced mode meassurement and set register pointer to first meas_data register
        ELSE 
          S <= '0';
        END IF;
        
      WHEN wait_meas =>
        -- measurement is done, write register pointer
        IF (meas_done = '1') THEN 
          S <= '1';
        ELSE S <= '0';
        END IF;
      WHEN read_meas => 
        -- read 6 bytes
        IF (val_data = '0') THEN 
          S <= '1';
        ELSE 
          m_done <= '1';
          S <= '0';
        END IF;

      WHEN OTHERS => NULL;
    END CASE;
  END PROCESS;

  out_reg: PROCESS(clk, rst)
  BEGIN 
    IF (rst = '1') THEN 
      rd_data <= (OTHERS => (OTHERS => '0'));
      meas_data <= (OTHERS => '0');
      val_data <= '0';
      r_idx <= 0;
      i2c_idx <= 0;
      config_done <= '0';
      rd_started <= '0';
      

    ELSIF clk = '1' AND clk'event THEN
      w_amt <= (OTHERS => '0');
      r_amt <= (OTHERS => '0');
      CASE state is 
        WHEN config =>
          w_amt <= std_logic_vector(to_unsigned(4, w_amt'LENGTH));
          IF (data_load = '1' AND i2c_idx < C_CONFIG_END) THEN
            i2c_idx <= i2c_idx + 1;
          END IF;
          IF (i2c_idx = C_CONFIG_END AND data_load = '1') THEN
            i2c_idx <= i2c_idx + 1;
            config_done <= '1';
          END IF;

        WHEN start_meas =>
          -- reset valid flag indicating data is nolonger safe to read
          val_data <= '0'; 
          w_amt <= std_logic_vector(to_unsigned(2, w_amt'LENGTH));
          IF (data_load = '1' AND i2c_idx < C_MEAS_END-1) THEN
            i2c_idx <= i2c_idx + 1;
          END IF;
          IF (i2c_idx = C_MEAS_END-1  AND data_load = '1') THEN
            i2c_idx <= i2c_idx + 1;
            -- reset index pointer for next read action 
            rd_started <= '1';
          END IF;

        WHEN wait_meas =>
          -- reset rd_started for next read action 
          -- waiting is done in the wait_50ms proccess  
          -- write gets started only when meas_done = '1' 
             w_amt <= std_logic_vector(to_unsigned(1, w_amt'LENGTH));
             IF (data_load = '1') THEN 
                i2c_idx <= C_MEAS_START;
                rd_started <= '0';
             END IF;
            

        WHEN read_meas =>


          -- read bytes
          r_amt <= std_logic_vector(to_unsigned(6, w_amt'LENGTH));
          IF (r_valid = '1' AND r_idx <= rd_data'HIGH) THEN
            rd_data(r_idx) <= data_o;
            r_idx <= r_idx + 1;
          END IF;
          IF (r_idx = rd_data'HIGH) THEN
            meas_data(31 DOWNTO 24) <= rd_data(0); -- pressure msb
            meas_data(23 DOWNTO 16) <= rd_data(1); -- pressure lsb
            meas_data(15 DOWNTO 8)  <= rd_data(3); -- index 2 skipped, full 0's. msb temp
            meas_data(7 DOWNTO 0)   <= rd_data(4);
            val_data <= '1'; -- set val data, its reset on the next meas start
            r_idx <= 0;
            -- index 5 skipped because its full of zeros on the set resolution
          END IF;

          
        WHEN OTHERS => NULL;
      END CASE; 
    END IF;
  END PROCESS;

  -- this process halts the device for 50 ms after the measurement was started
  -- to give the sensor time to collect the data
  wait_50ms: PROCESS(clk, rst)
  BEGIN
    IF (rst = '1') THEN
      s_meas_cnt <= 0;
      meas_done <= '0';
    ELSIF (clk = '1' AND clk'event) THEN
      meas_done <= '0'; -- default assignment 
      IF (rd_started = '1') THEN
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
