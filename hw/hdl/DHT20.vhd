----------------------------------------------------------------------------
--  % NAME        : DHT20.vhd %
--  % PROJECT     : Sensorhub %
--  % VERSION     : 1.0 %
--  % CREATED_BY  : Samy Gad %
--  % DATE_CREATED: 2026-12-07 %
--                                                                        --
--  DESCRIPTION:                                                          --
--  Defines transaction order to configure and use DHT20 Sensor
--                                                                        --
----------------------------------------------------------------------------
--  REVISION HISTORY                                                      --
--                                                                        --
--  VERSION    DATE        SIGN      CHANGE DESCRIPTION                   --
--  ------- ----------  ----------   ------------------                   --
--  1.0     2026-12-07  Gamy   Initial version.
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
  ENTITY DHT20 IS
    GENERIC(
      sysfreq : INTEGER := 50_000_000);
    PORT(clk : IN  STD_LOGIC;
         rst : IN  STD_LOGIC;
         m_req        : OUT   STD_LOGIC; -- signal to request usage of master 
         m_grnt       : IN    STD_LOGIC; -- signals usage of master was granted
         m_done       : OUT   STD_LOGIC; -- signals master is no longer needed 
         meas_data    : OUT   STD_LOGIC_VECTOR(39 DOWNTO 0);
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
         r_valid   : IN    STD_LOGIC;

         DEBUG : OUT STD_LOGIC
         );
  END ENTITY;

----------------------------------------------------------------------------
-- ARCHITECTURE DECLARATION.
----------------------------------------------------------------------------
ARCHITECTURE rtl OF DHT20 IS

  --------------------------------------------------------------------------
  -- TYPES, RECORDS, INTERNAL SIGNALS, FSM, CONSTANTS DECLARATION.
  --------------------------------------------------------------------------
   -- Arrays to store read and write data in
  TYPE byte_array IS ARRAY(NATURAL RANGE <>) OF STD_LOGIC_VECTOR(7 DOWNTO 0);
  
  TYPE fsm IS (wait_powerup, read_status1, read_status2, 
               error_config, 
               wait_config, wait_req, start_meas1, start_meas2, 
               wait_meas, read_meas1, read_meas2);
  SIGNAL state, next_state : fsm;
  
  CONSTANT C_ADDRESS : STD_LOGIC_VECTOR(6 DOWNTO 0) := "0111000";

  CONSTANT i2c_rom : byte_array(0 TO 2) :=
  (
    x"AC",      -- trigger measurement sqeuence
    x"33",
    x"00"      -- sequence end
  );

  CONSTANT reset_rom : byte_array(0 TO 8) :=
  (
    -- reset routine
    x"1B",  
    x"00",
    x"00",

    x"1C", 
    x"00",
    x"00",

    x"1E",
    x"00",
    x"00"
  );
  
  SIGNAL reg_rd_data : byte_array(0 TO 5);
  SIGNAL p_r_idx   : INTEGER RANGE 0 TO reg_rd_data'HIGH + 1;
  

  CONSTANT C_MEAS_START  : INTEGER := 0;
  CONSTANT C_MEAS_END    : INTEGER := 2;
  
  SIGNAL p_i2c_idx : INTEGER RANGE 0 TO i2c_rom'HIGH;
  SIGNAL p_rst_idx : INTEGER RANGE 0 TO reset_rom'HIGH;
  SIGNAL s_data_sel : STD_LOGIC := '1';

  SIGNAL   meas_done     : STD_LOGIC;
  CONSTANT C_POWERUP_CYCLES : INTEGER := (sysfreq / 1000) * 100;
  CONSTANT C_CONFIG_CYCLES : INTEGER := (sysfreq / 1000) * 10;
  CONSTANT C_MEAS_CYCLES : INTEGER := (sysfreq / 1000) * 80;
  SIGNAL   cnt_meas    : INTEGER RANGE 0 TO C_MEAS_CYCLES; 
  SIGNAL   cnt_powerup : INTEGER RANGE 0 TO C_POWERUP_CYCLES;
  SIGNAL   cnt_config  : INTEGER RANGE 0 TO C_CONFIG_CYCLES;
  
  SIGNAL s_powerup : STD_LOGIC;

  SIGNAL s_status_val : STD_LOGIC;
  
  SIGNAL humidity: STD_LOGIC_VECTOR(19 DOWNTO 0);
  SIGNAL temp: STD_LOGIC_VECTOR(19 DOWNTO 0);
  --------------------------------------------------------------------------
-- COMPONENTS DECLARATION
  --------------------------------------------------------------------------



BEGIN  -- start of architecture --


  --------------------------------------------------------------------------
  -- COMPONENTS INSTANTIATION
  --------------------------------------------------------------------------
    
  address <= c_address;
  sr <= '1';
  --------------------------------------------------------------------------
  -- COMBINATIONAL LOGIC
  --------------------------------------------------------------------------

  data_i <= i2c_rom(p_i2c_idx) WHEN s_data_sel = '1' ELSE
            reset_rom(p_rst_idx);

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
    DEBUG <= '0';
    CASE state IS
      when wait_powerup => 

        IF (s_powerup = '1' AND m_grnt = '1') THEN 
          next_state <= read_status1;
        END IF;
     

      when read_status1 => 

        -- master acccess was granted to enter this state
        -- start transaction
        S <= '1'; 
        r_amt <= std_logic_vector(to_unsigned(1, r_amt'LENGTH));
        next_state <= read_status2;

      WHEN read_status2 => 
        r_amt <= std_logic_vector(to_unsigned(1, r_amt'LENGTH));

        IF (s_status_val = '1') THEN
          IF (reg_rd_data(0) AND x"18") = x"18" THEN 
            next_state <= wait_config;
          ELSE 
            next_state <= error_config;
          END IF;
        END IF;

      WHEN error_config => 
        DEBUG <= '1';
      
      WHEN wait_config => 
        
        IF (config_done = '1') THEN 
          next_state <= wait_req;
        END IF;
      


      WHEN wait_req => 
      
        IF (rd_sensor = '1' AND m_grnt = '1') THEN
          next_state <= start_meas1;
        END IF;
     
      WHEN start_meas1 =>

        -- write trigger meas sequence
        S <= '1';
        w_amt <= std_logic_vector(to_unsigned(3, w_amt'LENGTH));
        next_state <= start_meas2; -- started transaction 
      
      WHEN start_meas2 =>  
        w_amt <= std_logic_vector(to_unsigned(3, w_amt'LENGTH));

        -- full trigger sequence was written to slave
        IF (rd_started = '1') THEN 
          next_state <= wait_meas;
        END IF; 
      
      WHEN wait_meas => 

        -- waited 80 ms
        IF (meas_done = '1' AND m_grnt = '1') THEN 
          next_state <= read_meas1;
        END IF;

      WHEN read_meas1 => 
       
        -- start read sequence
        -- read 6 bytes
        S <= '1';
        r_amt <= std_logic_vector(to_unsigned(6, r_amt'LENGTH));
        next_state <= read_meas2;
      
      WHEN read_meas2 => 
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
      state <= wait_powerup;
    ELSIF (clk = '1' AND clk'event) THEN 
      state <= next_state;
    END IF;
  END PROCESS;


  -- output net, handles alls combinatoric outputs
  out_net: PROCESS(all)
  BEGIN
    m_req <= '0';
    m_done <= '0';
    s_data_sel <= '1';
    CASE state is
     
      when wait_powerup => 

        -- powerup done, request master access
        IF (s_powerup = '1' AND m_grnt = '0') THEN
          m_req <= '1';
        END IF;
        
      when read_status2 => 

        IF (reg_rd_data(0) AND x"18") = x"18" THEN 
          m_done <= '1'; -- give up master if calibration is done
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
      rd_started <= '0';
      s_status_val <= '0';

    ELSIF clk = '1' AND clk'event THEN
      CASE state is

        WHEN read_status2 =>

          -- status byte received
          IF (r_valid = '1') THEN
            s_status_val <= '1';
            reg_rd_data(0) <= data_o;
          END IF;

        WHEN start_meas2 =>

          -- reset the valid flag indicating data is nolonger safe to read
          val_data <= '0';
          -- trigger sequence includes 3 bytes 
          IF (data_load = '1' AND p_i2c_idx < C_MEAS_END) THEN
            p_i2c_idx <= p_i2c_idx + 1;
          END IF;
          IF (p_i2c_idx = C_MEAS_END  AND data_load = '1') THEN
            -- reset index pointer for next read action
            p_i2c_idx <= c_meas_start;
            rd_started <= '1';
          END IF;

        WHEN wait_req => 
          IF (val_data = '1') THEN
            meas_data(39 DOWNTO 20) <= humidity;
            meas_data(19 DOWNTO 0) <= temp;
          END IF;
        WHEN wait_meas =>
          rd_started <= '0';
            

        WHEN read_meas2 =>


          -- read bytes
          -- hardware tests will show if status byte needs to be evaluated
          IF (r_valid = '1' AND p_r_idx <= reg_rd_data'HIGH) THEN
            reg_rd_data(p_r_idx) <= data_o;
            p_r_idx <= p_r_idx + 1;
          END IF;
          IF (p_r_idx = reg_rd_data'HIGH + 1) THEN
            humidity(19 DOWNTO 12) <= reg_rd_data(1);
            humidity(11 DOWNTO 4) <= reg_rd_data(2);
            humidity(3 DOWNTO 0) <= reg_rd_data(3)(7 DOWNTO 4);
            temp(19 DOWNTO 16) <= reg_rd_data(3)(3 DOWNTO 0);
            temp(15 DOWNTO 8) <= reg_rd_data(4);
            temp(7 DOWNTO 0) <= reg_rd_data(5);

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
  -- this process halts the device for 100 ms after powerup  
  -- to give the sensor time to calibrate 
  wait_100ms: PROCESS(clk, rst)
  BEGIN
    IF (rst = '1') THEN
      cnt_powerup <= 0;
      s_powerup <= '0';
    ELSIF (clk = '1' AND clk'event) THEN
      IF (state = wait_powerup) THEN
        cnt_powerup <= cnt_powerup + 1;
        IF (cnt_powerup = C_POWERUP_CYCLES - 1) THEN
          s_powerup <= '1';
          cnt_powerup <= 0;
        END IF;
      END IF;
    END IF;
  END PROCESS;

  -- this process halts the device for 10 ms after the calibration
  -- was confirmed before the first measurement can be read
  wait_10ms: PROCESS(clk, rst)
  BEGIN
    IF (rst = '1') THEN
      cnt_config <= 0;
      config_done <= '0';
    ELSIF (clk = '1' AND clk'event) THEN
      IF (state = wait_config) THEN
        cnt_config <= cnt_config + 1;
        IF (cnt_config = C_CONFIG_CYCLES - 1) THEN
          config_done <= '1';
          cnt_config  <= 0;
        END IF;
      END IF;
    END IF;
  END PROCESS;

  -- this process halts the device for 80 ms after the measurement was started
  -- to give the sensor time to collect the data
  wait_80ms: PROCESS(clk, rst)
  BEGIN
    IF (rst = '1') THEN
      cnt_meas <= 0;
      meas_done <= '0';
    ELSIF (clk = '1' AND clk'event) THEN
      IF (state = wait_meas) THEN
        cnt_meas <= cnt_meas + 1;
        IF (cnt_meas = C_MEAS_CYCLES - 1) THEN
          meas_done <= '1';
          cnt_meas <= 0;
        END IF;
      ELSE
        cnt_meas <= 0;
        meas_done <= '0';
      END IF;
    END IF;
  END PROCESS;
END ARCHITECTURE;
