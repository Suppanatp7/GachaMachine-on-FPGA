----------------------------------------------------------------------------------
-- debounce.vhd  (integrating / saturating-counter design)
--
-- Improvement over reset-on-change debounce:
--   OLD design: counter resets to 0 every time BTN != stable.
--               A constantly bouncing button can prevent the counter
--               from ever reaching the threshold.
--
--   NEW design: saturating up/down counter.
--               BTN=1 -> counter counts UP   (saturates at TICKS)
--               BTN=0 -> counter counts DOWN  (saturates at 0)
--               Stable output changes only when counter hits a bound.
--               Noise spikes shorter than TICKS cycles are ignored
--               completely - the counter just slows down, never resets.
--
-- Output:
--   STABLE  -- debounced button level (high = pressed)
--   PULSE   -- single-cycle HIGH pulse on confirmed rising edge
--
-- Timing (TICKS = 3,000,000 at 100 MHz = 30 ms):
--   Press accepted after button held HIGH for 30 ms
--   Release accepted after button held LOW  for 30 ms
--   Any glitch shorter than 30 ms is completely ignored
--
-- Generic:
--   TICKS  -- saturation threshold (default from gacha_pkg: 30 ms)
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library work;
use work.gacha_pkg.all;

entity debounce is
    generic (
        TICKS : natural := DEBOUNCE_TICKS
    );
    port (
        CLK    : in  std_logic;
        BTN    : in  std_logic;
        PULSE  : out std_logic;
        STABLE : out std_logic
    );
end entity debounce;

architecture Behavioral of debounce is

    -- Saturating counter: counts up when BTN=1, down when BTN=0
    -- Range 0..TICKS.  When it hits TICKS -> stable goes high.
    --                   When it hits 0    -> stable goes low.
    signal cnt      : natural range 0 to TICKS := 0;
    signal stable_r : std_logic := '0';
    signal prev_r   : std_logic := '0';  -- previous stable value for edge detect

begin

    STABLE <= stable_r;

    process(CLK)
    begin
        if rising_edge(CLK) then

            -- Default: no pulse
            PULSE <= '0';

            -- Integrating counter: increment toward BTN value
            if BTN = '1' then
                if cnt < TICKS then
                    cnt <= cnt + 1;
                end if;
            else
                if cnt > 0 then
                    cnt <= cnt - 1;
                end if;
            end if;

            -- Update stable output at saturation boundaries
            if cnt = TICKS then
                stable_r <= '1';
            elsif cnt = 0 then
                stable_r <= '0';
            end if;
            -- Between 0 and TICKS: stable_r holds its last value

            -- Generate single-cycle pulse on rising edge of stable
            prev_r <= stable_r;
            if stable_r = '1' and prev_r = '0' then
                PULSE <= '1';
            end if;

        end if;
    end process;

end architecture Behavioral;