----------------------------------------------------------------------------
--  % NAME        : sensorhub.vhd %
--  % PROJECT     : sensorhub %
--  % VERSION     : 1.0 %
--  % CREATED_BY  : Samy Gad %
--  % DATE_CREATED: 2026-12-21 %
--                                                                        --
--  DESCRIPTION:                                                          --
--  top level entity of the sensor hub project
--                                                                        --
----------------------------------------------------------------------------
--  REVISION HISTORY                                                      --
--                                                                        --
--  VERSION    DATE        SIGN      CHANGE DESCRIPTION                   --
--  ------- ----------  ----------   ------------------                   --
--  1.0     2026-12-21  Gamy   Initial version.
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

LIBRARY work;
USE work.all;

LIBRARY i2c;
USE i2c.all;


----------------------------------------------------------------------------
-- ENTITY DECLARATION.
----------------------------------------------------------------------------
  ENTITY sensorhub_top IS
    GENERIC(n_sens : INTEGER := 2);
    PORT(clk : IN  STD_LOGIC;
         rst : IN  STD_LOGIC;
         irq : OUT STD_LOGIC;
         DHT_TEMP : OUT std_logic_vector(19 DOWNTO 0);
         DHT_HUMID: OUT std_logic_vector(19 DOWNTO 0);
         BME_PRES : OUT std_logic_vector(19 DOWNTO 0);
         SDA : INOUT STD_LOGIC;
         SCL : INOUT STD_LOGIC
    );
  END ENTITY;

----------------------------------------------------------------------------
-- ARCHITECTURE DECLARATION.
----------------------------------------------------------------------------
ARCHITECTURE rtl OF sensorhub_top IS

  --------------------------------------------------------------------------
  -- TYPES, RECORDS, INTERNAL SIGNALS, FSM, CONSTANTS DECLARATION.
  --------------------------------------------------------------------------
  SIGNAL s_req   : std_logic_vector(n_sens-1 DOWNTO 0);
  SIGNAL s_grant : std_logic_vector(n_sens-1 DOWNTO 0);
  SIGNAL s_done  : std_logic_vector(n_sens-1 DOWNTO 0);

  -- master interface
  SIGNAL busy, s, sr, sl_nack, r_valid, data_load: std_logic;
  SIGNAL addr : std_logic_vector(6 DOWNTO 0);
  SIGNAL w_amt, r_amt : std_logic_vector(6 DOWNTO 0);
  SIGNAL data_i, data_o : std_logic_vector(7 DOWNTO 0);

  SIGNAL dht_s, dht_sr : STD_LOGIC;
  SIGNAL dht_addr, dht_wamt, dht_ramt : std_logic_vector(6 DOWNTO 0);
  SIGNAL dht_data_i  : STD_LOGIC_VECTOR(7 DOWNTO 0);
  SIGNAL DHT_meas_data : std_logic_vector(39 DOWNTO 0);
  SIGNAL dht_val_data, dht_config_done : std_logic;
  SIGNAL dht_rd_started : std_logic;

  SIGNAL bme_s, bme_sr  : STD_LOGIC;
  SIGNAL bme_addr, bme_wamt, bme_ramt : std_logic_vector(6 DOWNTO 0);
  SIGNAL bme_data_i  : STD_LOGIC_VECTOR(7 DOWNTO 0);
  SIGNAL bme_meas_data : std_logic_vector(39 DOWNTO 0);
  SIGNAL bme_val_data, bme_config_done : std_logic;
  SIGNAL bme_rd_started : std_logic;

  SIGNAL rd_sensor : std_logic;
  SIGNAL rnd_started : std_Logic;
  SIGNAL meas_done : STD_LOGIC;
  SIGNAL dht_started, bme_started : STD_LOGIC;
  
  SIGNAL ila_flags : STD_LOGIC_VECTOR(9 DOWNTO 0);
  SIGNAL cnt_irq : INTEGER RANGE 0 to 31;
  SIGNAL s_start_cnt: STD_LOGIC;
  --------------------------------------------------------------------------
  -- COMPONENTS DECLARATION
  --------------------------------------------------------------------------

  COMPONENT master_cntrl IS
    GENERIC(n_sens: INTEGER := 1);
    PORT(clk : IN STD_LOGIC;
         rst : IN STD_LOGIC;
         req : IN STD_LOGIC_VECTOR(n_sens-1 DOWNTO 0);
         done  : IN STD_LOGIC_VECTOR(n_sens-1 DOWNTO 0);
         grant : OUT STD_LOGIC_VECTOR(n_sens-1 DOWNTO 0);
         busy : IN STD_LOGIC
    );
  END COMPONENT;

  COMPONENT ila_0
    PORT (
        clk : IN STD_LOGIC;
        probe0 : IN STD_LOGIC_VECTOR(19 DOWNTO 0); 
        probe1 : IN STD_LOGIC_VECTOR(19 DOWNTO 0); 
        probe2 : IN STD_LOGIC_VECTOR(19 DOWNTO 0);
        probe3 : IN STD_LOGIC_VECTOR(9 DOWNTO 0)
    );
END COMPONENT  ;

BEGIN  -- start of architecture --


  --------------------------------------------------------------------------
  -- COMPONENTS INSTANTIATION
  --------------------------------------------------------------------------
  
  master_cntrl_inst: master_cntrl
   generic map(
      n_sens => n_sens 
   )
   port map(
      clk => clk,
      rst => rst,
      req => s_req,
      done => s_done,
      grant => s_grant,
      busy => busy
  );

  i2c_master: entity i2c.i2c_master
   generic map(
      sys_freq => 100_000_000,
      scl_freq => 200_000
  )
   port map(
      clk => clk,
      rst => rst,
      busy => busy,
      s => s,
      sr => sr,
      sl_nack => sl_nack,
      addr => addr,
      w_amt => w_amt,
      r_amt => r_amt,
      data_i => data_i,
      data_o => data_o,
      r_valid => r_valid,
      data_load => data_load,
      sda => sda,
      scl => scl
  );



  dht20: entity work.dht20
   generic map(
      sysfreq => 100_000_000
  )
   port map(
      clk => clk,
      rst => rst,
      m_req => s_req(0),
      m_grnt => s_grant(0),
      m_done => s_done(0),
      meas_data => dht_meas_data,
      val_data => dht_val_data,
      config_done => dht_config_done,
      rd_sensor => rd_sensor,
      rd_started => dht_rd_started,
      -- dh master interface
      data_load => data_load,
      s => dht_s,
      sr => dht_sr,
      busy => busy,
      address => dht_addr,
      w_amt => dht_wamt,
      r_amt => dht_ramt,
      data_i => dht_data_i,
      data_o => data_o,
      r_valid => r_valid,
      debug => open
  );

  bmp280_inst: entity work.bmp280
   generic map(
      sysfreq => 100_000_000 
  )
   port map(
      clk => clk,
      rst => rst,
      m_req => s_req(1),
      m_grnt => s_grant(1),
      m_done => s_done(1),
      meas_data => bme_meas_data,
      val_data => bme_val_data,
      config_done => bme_config_done,
      rd_sensor => rd_sensor,
      rd_started => bme_rd_started,
      -- 
      data_load => data_load,
      s => bme_s,
      sr => bme_sr,
      busy => busy,
      address => bme_addr,
      w_amt => bme_wamt,
      r_amt => bme_ramt,
      data_i => bme_data_i,
      data_o => data_o,
      r_valid => r_valid
  );

  ila_flags <= irq & bme_val_data & dht_val_data & rd_sensor & s_grant(0) & s_grant(1) & busy & sl_nack & SDA & SCL;
    ila : ila_0
    PORT MAP (
        clk => clk,
        probe0 => DHT_TEMP, 
        probe1 => DHT_HUMID, 
        probe2 => BME_PRES,
        probe3 => ila_flags
    );
  --------------------------------------------------------------------------
  -- COMBINATIONAL LOGIC
  --------------------------------------------------------------------------
  
  addr <= dht_addr when s_grant = "01" else 
          bme_addr when s_grant = "10" else 
          (OTHERS => '0');

  s <=    dht_s when s_grant = "01" else 
          bme_s when s_grant = "10" else 
          '0';

  sr <=   dht_sr when s_grant = "01" else 
          bme_sr when s_grant = "10" else 
          '0';

  
  w_amt <= dht_wamt when s_grant = "01" else 
           bme_wamt when s_grant = "10" else 
           (OTHERS => '0');

  r_amt <= dht_ramt when s_grant = "01" else 
           bme_ramt when s_grant = "10" else 
           (OTHERS => '0');
  
  data_i <= dht_data_i when s_grant = "01" else 
            bme_data_i when s_grant = "10" else 
            (OTHERS => '0');


  dht_humid <= dht_meas_data(39 DOWNTO 20);
  dht_temp  <= dht_meas_data(19 DOWNTO 0);
  bme_pres  <= bme_meas_data(39 DOWNTO 20);



  
  --------------------------------------------------------------------------
  -- SEQUENTIAL LOGIC
  --------------------------------------------------------------------------
  
  start_rd: PROCESS(all)
  BEGIN
    IF (rst = '1') THEN
      rd_sensor   <= '0';
      rnd_started <= '0';
      meas_done   <= '0';
      dht_started <= '0';
      bme_started <= '0';
      s_start_cnt <= '0';
    ELSIF clk = '1' AND clk'event THEN
      IF (dht_config_done = '1' AND bme_config_done = '1') THEN
        -- modules expect rd_sensor as a level until they report rd_started
        IF (rnd_started = '0') THEN
          rd_sensor   <= '1';
          rnd_started <= '1';
          dht_started <= '0';
          bme_started <= '0';
        END IF;

        -- rd_started is only a short pulse, keep it per sensor
        IF (dht_rd_started = '1') THEN
          dht_started <= '1';
        END IF;
        IF (bme_rd_started = '1') THEN
          bme_started <= '1';
        END IF;

        -- rnd_started guard: flags of the previous round are still set in the start cycle
        IF (rnd_started = '1' AND dht_started = '1' AND bme_started = '1') THEN
          rd_sensor <= '0';
        END IF;

        meas_done <= dht_val_data AND bme_val_data;
        IF (meas_done = '0' AND dht_val_data = '1' AND bme_val_data = '1') THEN
          s_start_cnt <= '1';
          rnd_started <= '0';
        END IF;

        IF (cnt_irq = 31) THEN 
          s_start_cnt <= '0';
        END IF;
      END IF;
    END IF;
  END PROCESS;

  counter: PROCESS(all)
  BEGIN
    IF rst = '1' THEN 
      cnt_irq <= 0;
      irq <= '0';
    ELSIF clk = '1' AND clk'event THEN
      IF (s_start_cnt = '1') THEN 
        irq <= '1';
        IF cnt_irq = 31 THEN
          irq <= '0';
          cnt_irq <= 0;
        ELSE 
          cnt_irq <= cnt_irq + 1;
        END IF;
      END IF;
    END IF;
  END PROCESS;
  
  END ARCHITECTURE;
