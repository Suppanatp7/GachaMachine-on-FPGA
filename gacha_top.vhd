----------------------------------------------------------------------------------
-- gacha_top.vhd  (merged FSM + display + LED)
--
-- All game logic, display, and LED output live in ONE architecture.
-- Internal signals are shared directly - no inter-entity port type
-- inference issues that caused random stock values and skipped animation.
--
-- Sub-modules kept separate (no data-type issues):
--   debounce.vhd  - std_logic only, no natural ports
--   lfsr.vhd      - std_logic_vector only, no natural ports
--
-- Nexys A7 100T pin mapping:
--   CLK  = E3
--   BTNC = N17  BTNL = P17  BTNR = M17  BTNU = M18  BTND = P18
--   SEG(0..6) = T10 R10 K16 K13 P15 T11 L18  (a..g, active-LOW)
--   DP   = H15
--   AN(0..7) = J17 J18 T9 J14 P14 T14 K2 U13 (AN0=rightmost, active-LOW)
--   LED(0..15) = H17..V11
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library work;
use work.gacha_pkg.all;
use work.gacha_fsm_pkg.all;

entity gacha_top is
    port (
        CLK  : in  std_logic;
        BTNC : in  std_logic;
        BTNL : in  std_logic;
        BTNR : in  std_logic;
        BTNU : in  std_logic;
        BTND : in  std_logic;
        SW   : in  std_logic_vector(15 downto 0);
        LED  : out std_logic_vector(15 downto 0);
        SEG  : out std_logic_vector(6 downto 0);
        DP   : out std_logic;
        AN   : out std_logic_vector(7 downto 0)
    );
end entity gacha_top;

architecture Behavioral of gacha_top is

    -------------------------------------------------------------------
    -- Debounced pulses
    -------------------------------------------------------------------
    signal pulse_c : std_logic;
    signal pulse_l : std_logic;
    signal pulse_r : std_logic;
    signal pulse_u : std_logic;
    signal pulse_d : std_logic;

    -------------------------------------------------------------------
    -- LFSR random value
    -------------------------------------------------------------------
    signal lfsr_val : std_logic_vector(15 downto 0);

    -------------------------------------------------------------------
    -- Game state (all internal signals - no inter-entity port issues)
    -------------------------------------------------------------------
    signal state_r     : state_t := ST_MENU;
    signal stock_r     : arr4    := (5, 5, 5, 5);
    signal pulled_r    : arr4    := (0, 0, 0, 0);
    signal wallet_r    : natural range 0 to MAX_WALLET := 20;
    signal topup_r     : natural range 0 to MAX_TOPUP  := 0;
    signal dev_r       : std_logic := '0';
    signal menu_r      : natural range 0 to 3 := 0;
    signal stock_cur_r : natural range 0 to NUM_ITEMS-1 := 0;
    signal hist_cur_r  : natural range 0 to NUM_ITEMS-1 := 0;
    signal gacha_res_r : natural range 0 to NUM_ITEMS-1 := 0;
    signal spin_frame_r: natural range 0 to SPIN_FRAMES := 0;
    signal spin_show_r : natural range 0 to NUM_ITEMS-1 := 0;
    signal spin_tick_r : natural range 0 to SPIN_SLOW   := 0;

    -- Pre-computed pick pipeline
    -- tot_count and pick_reg update every clock so the divider
    -- has a full cycle to settle - no timing pressure at pull time
    signal tot_count : natural range 0 to NUM_ITEMS * MAX_STOCK := 0;
    signal pick_reg  : unsigned(8 downto 0) := (others => '0');

    -------------------------------------------------------------------
    -- Blink clock
    -------------------------------------------------------------------
    signal blink_cnt : natural range 0 to BLINK_HALF := 0;
    signal blink_on  : std_logic := '1';

    -------------------------------------------------------------------
    -- 7-segment mux
    -------------------------------------------------------------------
    signal mux_cnt   : natural range 0 to MUX_TICKS := 0;
    signal mux_sel   : natural range 0 to 7 := 0;
    signal seg_buf_s : seg_buf_t := (others => SEG_BLK);

begin

    DP <= '1';

    -------------------------------------------------------------------
    -- Pick pipeline: pre-compute (LFSR mod total_stock) every clock.
    -- This gives the combinatorial divider a full 10 ns cycle with
    -- no other logic in series - Vivado meets timing easily.
    -- pick_reg is valid on the clock AFTER any stock/lfsr change,
    -- which is always true when ST_GACHA_CONFIRM fires (the player
    -- took at least 30 ms to press the button).
    -------------------------------------------------------------------
    process(CLK)
        variable t : natural range 0 to NUM_ITEMS * MAX_STOCK;
        variable t9 : unsigned(8 downto 0);
    begin
        if rising_edge(CLK) then
            t := 0;
            for i in 0 to NUM_ITEMS-1 loop
                t := t + stock_r(i);
            end loop;
            tot_count <= t;
            if t > 0 then
                t9 := to_unsigned(t, 9);
                pick_reg <= unsigned(lfsr_val(8 downto 0)) mod t9;
            else
                pick_reg <= (others => '0');
            end if;
        end if;
    end process;

    -------------------------------------------------------------------
    -- Debounce instances
    -------------------------------------------------------------------
    U_DBC : entity work.debounce port map (CLK=>CLK, BTN=>BTNC, PULSE=>pulse_c, STABLE=>open);
    U_DBL : entity work.debounce port map (CLK=>CLK, BTN=>BTNL, PULSE=>pulse_l, STABLE=>open);
    U_DBR : entity work.debounce port map (CLK=>CLK, BTN=>BTNR, PULSE=>pulse_r, STABLE=>open);
    U_DBU : entity work.debounce port map (CLK=>CLK, BTN=>BTNU, PULSE=>pulse_u, STABLE=>open);
    U_DBD : entity work.debounce port map (CLK=>CLK, BTN=>BTND, PULSE=>pulse_d, STABLE=>open);

    -------------------------------------------------------------------
    -- LFSR
    -------------------------------------------------------------------
    U_LFSR : entity work.lfsr port map (CLK=>CLK, VAL=>lfsr_val);

    -------------------------------------------------------------------
    -- Blink clock (1 Hz)
    -------------------------------------------------------------------
    process(CLK)
    begin
        if rising_edge(CLK) then
            if blink_cnt = BLINK_HALF then
                blink_cnt <= 0;
                blink_on  <= not blink_on;
            else
                blink_cnt <= blink_cnt + 1;
            end if;
        end if;
    end process;

    -------------------------------------------------------------------
    -- Main FSM (clocked)
    -------------------------------------------------------------------
    process(CLK)
        variable tot    : natural range 0 to NUM_ITEMS * MAX_STOCK;
        variable pick   : natural range 0 to NUM_ITEMS * MAX_STOCK;
        variable ridx   : natural range 0 to NUM_ITEMS-1;
        variable found  : boolean;
        variable maxad  : natural range 0 to MAX_TOPUP;
        variable slim   : natural range 0 to SPIN_SLOW;
    begin
        if rising_edge(CLK) then
            case state_r is

                when ST_MENU =>
                    if pulse_l = '1' then
                        if menu_r = 0 then menu_r <= 3;
                        else menu_r <= menu_r - 1; end if;
                    elsif pulse_r = '1' then
                        if menu_r = 3 then menu_r <= 0;
                        else menu_r <= menu_r + 1; end if;
                    elsif pulse_c = '1' then
                        case menu_r is
                            when 0 => state_r <= ST_GACHA_IDLE;
                            when 1 => state_r <= ST_STOCK_VIEW;  stock_cur_r <= 0;
                            when 2 => state_r <= ST_HISTORY;     hist_cur_r  <= 0;
                            when 3 => dev_r   <= not dev_r;
                            when others => null;
                        end case;
                    end if;

                when ST_GACHA_IDLE =>
                    if pulse_d = '1' then
                        state_r <= ST_MENU;
                    elsif pulse_u = '1' then
                        state_r <= ST_GACHA_WALLET;
                    elsif pulse_c = '1' then
                        tot := 0;
                        for i in 0 to NUM_ITEMS-1 loop tot := tot + stock_r(i); end loop;
                        if tot = 0 then
                            state_r <= ST_GACHA_SOLD;
                        elsif wallet_r < COIN_COST then
                            state_r <= ST_GACHA_NOCOIN;
                        else
                            state_r <= ST_GACHA_CONFIRM;
                        end if;
                    end if;

                when ST_GACHA_WALLET =>
                    if pulse_d = '1' then
                        state_r <= ST_GACHA_IDLE;
                    elsif pulse_c = '1' then
                        topup_r <= 0;
                        state_r <= ST_GACHA_TOPUP;
                    end if;

                when ST_GACHA_TOPUP =>
                    maxad := MAX_WALLET - wallet_r;
                    if maxad > MAX_TOPUP then maxad := MAX_TOPUP; end if;
                    if pulse_u = '1' then
                        if topup_r + 5 <= maxad then topup_r <= topup_r + 5;
                        else topup_r <= maxad; end if;
                    elsif pulse_d = '1' then
                        if topup_r >= 5 then topup_r <= topup_r - 5;
                        else topup_r <= 0; end if;
                    elsif pulse_c = '1' then
                        if wallet_r + topup_r > MAX_WALLET then wallet_r <= MAX_WALLET;
                        else wallet_r <= wallet_r + topup_r; end if;
                        topup_r <= 0;
                        state_r <= ST_GACHA_WALLET;
                    end if;

                when ST_GACHA_CONFIRM =>
                    if pulse_c = '1' then
                        -- Use pre-computed tot_count (pipeline registered)
                        tot := tot_count;
                        if tot = 0 then
                            state_r <= ST_GACHA_SOLD;
                        else
                            -- Use pre-pipelined pick_reg - divider already settled
                            -- last clock, zero timing pressure here
                            pick   := to_integer(pick_reg);
                            ridx   := 0;
                            found  := false;
                            for i in 0 to NUM_ITEMS-1 loop
                                if not found then
                                    if stock_r(i) > 0 then
                                        if pick < stock_r(i) then
                                            ridx := i; found := true;
                                        else
                                            pick := pick - stock_r(i);
                                        end if;
                                    end if;
                                end if;
                            end loop;
                            if found then
                                wallet_r <= wallet_r - COIN_COST;
                                stock_r(ridx) <= stock_r(ridx) - 1;
                                if pulled_r(ridx) < 99 then
                                    pulled_r(ridx) <= pulled_r(ridx) + 1;
                                end if;
                                gacha_res_r  <= ridx;
                                spin_frame_r <= 0;
                                spin_tick_r  <= 0;
                                spin_show_r  <= 0;
                                state_r      <= ST_GACHA_SPIN;
                            else
                                state_r <= ST_GACHA_SOLD;
                            end if;
                        end if;
                    elsif pulse_l = '1' or pulse_r = '1' or
                          pulse_u = '1' or pulse_d = '1' then
                        state_r <= ST_GACHA_IDLE;
                    end if;

                when ST_GACHA_NOCOIN =>
                    if pulse_u = '1' then state_r <= ST_GACHA_WALLET;
                    elsif pulse_d = '1' then state_r <= ST_GACHA_IDLE;
                    end if;

                when ST_GACHA_SPIN =>
                    if spin_frame_r < 11 then slim := SPIN_FAST;
                    elsif spin_frame_r < 17 then slim := SPIN_MID;
                    else slim := SPIN_SLOW;
                    end if;
                    if spin_tick_r >= slim then
                        spin_tick_r <= 0;
                        if spin_frame_r >= SPIN_FRAMES then
                            state_r <= ST_GACHA_RESULT;
                        else
                            if spin_frame_r >= SPIN_FRAMES - 3 then
                                spin_show_r <= gacha_res_r;
                            else
                                spin_show_r <= to_integer(unsigned(lfsr_val(1 downto 0)));
                            end if;
                            spin_frame_r <= spin_frame_r + 1;
                        end if;
                    else
                        spin_tick_r <= spin_tick_r + 1;
                    end if;

                when ST_GACHA_RESULT =>
                    if pulse_c = '1' or pulse_d = '1' then state_r <= ST_GACHA_IDLE; end if;

                when ST_GACHA_SOLD =>
                    if pulse_c = '1' or pulse_d = '1' then state_r <= ST_GACHA_IDLE; end if;

                when ST_STOCK_VIEW =>
                    if pulse_d = '1' then state_r <= ST_MENU;
                    elsif pulse_l = '1' then
                        if stock_cur_r = 0 then stock_cur_r <= NUM_ITEMS-1;
                        else stock_cur_r <= stock_cur_r - 1; end if;
                    elsif pulse_r = '1' then
                        if stock_cur_r = NUM_ITEMS-1 then stock_cur_r <= 0;
                        else stock_cur_r <= stock_cur_r + 1; end if;
                    elsif pulse_c = '1' and dev_r = '1' then
                        state_r <= ST_STOCK_EDIT;
                    end if;

                when ST_STOCK_EDIT =>
                    if pulse_c = '1' then state_r <= ST_STOCK_VIEW;
                    elsif pulse_l = '1' then
                        if stock_cur_r = 0 then stock_cur_r <= NUM_ITEMS-1;
                        else stock_cur_r <= stock_cur_r - 1; end if;
                    elsif pulse_r = '1' then
                        if stock_cur_r = NUM_ITEMS-1 then stock_cur_r <= 0;
                        else stock_cur_r <= stock_cur_r + 1; end if;
                    elsif pulse_u = '1' then
                        if stock_r(stock_cur_r) = MAX_STOCK then stock_r(stock_cur_r) <= 0;
                        else stock_r(stock_cur_r) <= stock_r(stock_cur_r) + 1; end if;
                    elsif pulse_d = '1' then
                        if stock_r(stock_cur_r) = 0 then stock_r(stock_cur_r) <= MAX_STOCK;
                        else stock_r(stock_cur_r) <= stock_r(stock_cur_r) - 1; end if;
                    end if;

                when ST_HISTORY =>
                    if pulse_d = '1' then state_r <= ST_MENU;
                    elsif pulse_l = '1' then
                        if hist_cur_r = 0 then hist_cur_r <= NUM_ITEMS-1;
                        else hist_cur_r <= hist_cur_r - 1; end if;
                    elsif pulse_r = '1' then
                        if hist_cur_r = NUM_ITEMS-1 then hist_cur_r <= 0;
                        else hist_cur_r <= hist_cur_r + 1; end if;
                    elsif pulse_c = '1' then state_r <= ST_HIST_CONFIRM;
                    end if;

                when ST_HIST_CONFIRM =>
                    if pulse_c = '1' then
                        pulled_r <= (0, 0, 0, 0);
                        state_r  <= ST_HISTORY;
                    elsif pulse_l = '1' or pulse_r = '1' or
                          pulse_u = '1' or pulse_d = '1' then
                        state_r <= ST_HISTORY;
                    end if;

                when others => state_r <= ST_MENU;

            end case;
        end if;
    end process;

    -------------------------------------------------------------------
    -- Display logic (combinatorial) - reads internal signals directly,
    -- no inter-entity port width mismatch possible
    -------------------------------------------------------------------
    process(state_r, menu_r, blink_on, wallet_r, topup_r,
            stock_r, pulled_r, stock_cur_r, hist_cur_r,
            gacha_res_r, spin_frame_r, spin_show_r)
        variable v      : natural range 0 to 99;
        variable n      : natural range 1 to 4;
        variable B      : std_logic;
        variable seg_buf : seg_buf_t;
    begin
        B := blink_on;
        seg_buf := (others => SEG_BLK);

        case state_r is

            when ST_MENU =>
                if menu_r /= 0 or B = '1' then seg_buf(7) := SEG_1; end if;
                if menu_r /= 1 or B = '1' then seg_buf(5) := SEG_2; end if;
                if menu_r /= 2 or B = '1' then seg_buf(3) := SEG_3; end if;
                if menu_r /= 3 or B = '1' then seg_buf(1) := SEG_4; end if;

            when ST_GACHA_IDLE =>
                seg_buf(7) := SEG_G; seg_buf(6) := SEG_A; seg_buf(5) := SEG_C;
                seg_buf(4) := SEG_H; seg_buf(3) := SEG_A;

            when ST_GACHA_WALLET =>
                -- "Coin  XX"
                seg_buf(7) := SEG_C; seg_buf(6) := SEG_o;
                seg_buf(5) := SEG_i; seg_buf(4) := SEG_n;
                seg_buf(1) := i2s(wallet_r / 10);
                seg_buf(0) := i2s(wallet_r mod 10);

            when ST_GACHA_TOPUP =>
                -- "Add  XX" (XX blinks)
                seg_buf(7) := SEG_A; seg_buf(6) := SEG_d; seg_buf(5) := SEG_d;
                if B = '1' then
                    seg_buf(1) := i2s(topup_r / 10);
                    seg_buf(0) := i2s(topup_r mod 10);
                end if;

            when ST_GACHA_CONFIRM =>
                -- "Put    5" (5 blinks)
                seg_buf(7) := SEG_P; seg_buf(6) := SEG_u; seg_buf(5) := SEG_t;
                if B = '1' then seg_buf(0) := SEG_5; end if;

            when ST_GACHA_NOCOIN =>
                -- "no Coin "
                seg_buf(7) := SEG_n; seg_buf(6) := SEG_o;
                seg_buf(4) := SEG_C; seg_buf(3) := SEG_o;
                seg_buf(2) := SEG_i; seg_buf(1) := SEG_n;

            when ST_GACHA_SPIN =>
                -- Even frames: all 8s flash. Odd: "- - N"
                if spin_frame_r mod 2 = 0 then
                    for k in 0 to 7 loop seg_buf(k) := SEG_8; end loop;
                else
                    seg_buf(5) := SEG_DASH; seg_buf(3) := SEG_DASH;
                    seg_buf(1) := i2s(spin_show_r + 1);
                end if;

            when ST_GACHA_RESULT =>
                -- " ItE-N  "
                seg_buf(6) := SEG_I; seg_buf(5) := SEG_t;
                seg_buf(4) := SEG_E; seg_buf(3) := SEG_DASH;
                seg_buf(2) := i2s(gacha_res_r + 1);

            when ST_GACHA_SOLD =>
                -- "SoLdoUt "
                seg_buf(7) := SEG_S; seg_buf(6) := SEG_o; seg_buf(5) := SEG_L;
                seg_buf(4) := SEG_d; seg_buf(3) := SEG_o;
                seg_buf(2) := SEG_U; seg_buf(1) := SEG_t;

            when ST_STOCK_VIEW =>
                -- "ItEN-  XX"  N blinks
                -- Digits: 7=I 6=t 5=E 4=N(blinks) 3=- 2=blank 1=tens 0=units
                n := stock_cur_r + 1;
                v := stock_r(stock_cur_r);
                seg_buf(7) := SEG_I; seg_buf(6) := SEG_t;
                seg_buf(5) := SEG_E;
                if B = '1' then seg_buf(4) := i2s(n); end if;
                seg_buf(3) := SEG_DASH;
                seg_buf(1) := i2s(v / 10);
                seg_buf(0) := i2s(v mod 10);

            when ST_STOCK_EDIT =>
                -- "ItEN-  XX"  N solid, XX blinks
                -- Digits: 7=I 6=t 5=E 4=N(solid) 3=- 2=blank 1=tens(blinks) 0=units(blinks)
                n := stock_cur_r + 1;
                v := stock_r(stock_cur_r);
                seg_buf(7) := SEG_I; seg_buf(6) := SEG_t;
                seg_buf(5) := SEG_E; seg_buf(4) := i2s(n);
                seg_buf(3) := SEG_DASH;
                if B = '1' then
                    seg_buf(1) := i2s(v / 10);
                    seg_buf(0) := i2s(v mod 10);
                end if;

            when ST_HISTORY =>
                -- "ItEN-  XX"  all solid
                -- Digits: 7=I 6=t 5=E 4=N 3=- 2=blank 1=tens 0=units
                n := hist_cur_r + 1;
                v := pulled_r(hist_cur_r);
                seg_buf(7) := SEG_I; seg_buf(6) := SEG_t;
                seg_buf(5) := SEG_E; seg_buf(4) := i2s(n);
                seg_buf(3) := SEG_DASH;
                seg_buf(1) := i2s(v / 10);
                seg_buf(0) := i2s(v mod 10);

            when ST_HIST_CONFIRM =>
                -- "SurE?" all blink
                if B = '1' then
                    seg_buf(7) := SEG_S; seg_buf(6) := SEG_u;
                    seg_buf(5) := SEG_r; seg_buf(4) := SEG_E;
                    seg_buf(3) := SEG_QUES;
                end if;

            when others =>
                seg_buf := (others => SEG_BLK);

        end case;

        seg_buf_s <= seg_buf;
    end process;

    -------------------------------------------------------------------
    -- 7-segment mux counter
    -------------------------------------------------------------------
    process(CLK)
    begin
        if rising_edge(CLK) then
            if mux_cnt = MUX_TICKS then
                mux_cnt <= 0;
                if mux_sel = 7 then mux_sel <= 0;
                else mux_sel <= mux_sel + 1; end if;
            else
                mux_cnt <= mux_cnt + 1;
            end if;
        end if;
    end process;

    process(mux_sel)
    begin
        AN <= (others => '1');
        AN(mux_sel) <= '0';
    end process;

    SEG <= seg_buf_s(mux_sel);

    -------------------------------------------------------------------
    -- LED output (combinatorial)
    -- LED(0)     = dev mode ON
    -- LED(15)     = gacha mode active
    -- LED(14)     = stock mode active
    -- LED(13)     = history mode active
    -- LED(12)     = dev-toggle selected in menu
    -- LED(7..4) = item 1..4 has stock
    -------------------------------------------------------------------
    process(state_r, menu_r, stock_r, dev_r)
    begin
        LED <= (others => '0');
        LED(0) <= dev_r;
        for i in 0 to NUM_ITEMS-1 loop
            if stock_r(i) > 0 then LED(7 - i) <= '1'; end if;
        end loop;
        case state_r is
            when ST_MENU =>
                case menu_r is
                    when 0      => LED(15) <= '1';
                    when 1      => LED(14) <= '1';
                    when 2      => LED(13) <= '1';
                    when 3      => LED(12) <= '1';
                    when others => null;
                end case;
            when ST_GACHA_IDLE | ST_GACHA_WALLET | ST_GACHA_TOPUP  |
                 ST_GACHA_CONFIRM | ST_GACHA_NOCOIN | ST_GACHA_SPIN |
                 ST_GACHA_RESULT  | ST_GACHA_SOLD =>
                LED(15) <= '1';
            when ST_STOCK_VIEW | ST_STOCK_EDIT =>
                LED(14) <= '1';
            when ST_HISTORY | ST_HIST_CONFIRM =>
                LED(13) <= '1';
            when others => null;
        end case;
    end process;

end architecture Behavioral;