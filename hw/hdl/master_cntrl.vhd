----------------------------------------------------------------------------
--  % NAME        : master_cntrl.vhd %
--  % PROJECT     : sensorhub %
--  % VERSION     : 1.0 %
--  % CREATED_BY  : Samy Gad %
--  % DATE_CREATED: 2026-12-21 %
--                                                                        --
--  DESCRIPTION:                                                          --
--  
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


----------------------------------------------------------------------------
-- ENTITY DECLARATION.
----------------------------------------------------------------------------
  ENTITY master_cntrl IS
    GENERIC(n_sens: INTEGER := 1);
    PORT(clk : IN STD_LOGIC;
         rst : IN STD_LOGIC;
         req : IN STD_LOGIC_VECTOR(n_sens-1 DOWNTO 0);
         done  : IN STD_LOGIC_VECTOR(n_sens-1 DOWNTO 0);
         grant : OUT STD_LOGIC_VECTOR(n_sens-1 DOWNTO 0);
         busy : IN STD_LOGIC
    );
  END ENTITY;

----------------------------------------------------------------------------
-- ARCHITECTURE DECLARATION.
----------------------------------------------------------------------------
ARCHITECTURE rtl OF master_cntrl IS

  --------------------------------------------------------------------------
  -- TYPES, RECORDS, INTERNAL SIGNALS, FSM, CONSTANTS DECLARATION.
  --------------------------------------------------------------------------
  TYPE fsm is (idle, granted, released);
  SIGNAL state, next_state : fsm;

  SIGNAL s_req   : STD_LOGIC_VECTOR(n_sens-1 DOWNTO 0);
  SIGNAL s_done  : STD_LOGIC_VECTOR(n_sens-1 DOWNTO 0);
  SIGNAL s_grant : STD_LOGIC_VECTOR(n_sens-1 DOWNTO 0);

  SIGNAL p_cur_sen : INTEGER RANGE 0 TO n_sens-1;
  --------------------------------------------------------------------------
  -- COMPONENTS DECLARATION
  --------------------------------------------------------------------------



BEGIN  -- start of architecture --



  --------------------------------------------------------------------------
  -- COMBINATIONAL LOGIC
  --------------------------------------------------------------------------
  
  s_req  <= req;
  s_done <= done;
  grant  <= s_grant;

  --------------------------------------------------------------------------
  -- FSM
  --------------------------------------------------------------------------

  sens_cnt: PROCESS(all)
  BEGIN
    IF (rst = '1') THEN 
      p_cur_sen <= 0;
    ELSIF clk = '1' AND clk'event THEN 
      case state is 
        WHEN idle => 
        
        IF (s_req(p_cur_sen) = '0') THEN 
          IF (p_cur_sen = n_sens - 1) THEN 
            p_cur_sen <= 0;                   -- wrap around
          ELSIF (p_cur_sen /= n_sens - 1) THEN 
            p_cur_sen <= p_cur_sen + 1;       -- check next sensor
          END IF;
        END IF;
        WHEN released => 

          IF (p_cur_sen = n_sens - 1) THEN 
            p_cur_sen <= 0;                   -- wrap around
          ELSE 
            p_cur_sen <= p_cur_sen + 1;       -- increment pointer
          END IF;

        WHEN OTHERS => 
          NULL;
      END CASE;
    END IF;
  END PROCESS;

  in_net: PROCESS(all)
  BEGIN
    next_state <= state;
      case state is 
        WHEN idle => 
    
          IF (s_req(p_cur_sen) = '1') THEN 
            next_state <= granted;
          END IF;
        
        WHEN granted => 
          IF (s_done(p_cur_sen) = '1') THEN   -- check if sensor signaled its done with master 
            next_state <= released;
          END IF;

        WHEN released =>

          IF (busy = '0') THEN 
            next_state <= idle;                 -- back to idle
          END IF;

      END CASE;
  END PROCESS;

  mem: PROCESS(all)
  BEGIN
    IF (rst = '1') THEN 
      state <= idle;
    ELSIF clk = '1' AND clk'event THEN 
      state <= next_state;
    END IF;
  END PROCESS;

  out_net: PROCESS(all)
  BEGIN 
    s_grant <= (OTHERS => '0');
    CASE state is
      WHEN idle => 
        
        NULL;

      WHEN granted => 
        
        s_grant(p_cur_sen) <= '1';

      WHEN released =>

        IF (busy = '0') THEN  
          s_grant(p_cur_sen) <= '0';
        END IF;

    END CASE;

  END PROCESS;



END ARCHITECTURE;
