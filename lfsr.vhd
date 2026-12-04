----------------------------------------------------------------------------------
-- lfsr.vhd
-- 16-bit Galois LFSR (maximal-length, taps 16,15,13,4).
-- Shifts every clock cycle producing 65,535 unique values before repeating.
-- Used as the entropy source for the gacha pull random pick.
--
-- Ports:
--   CLK  -- system clock
--   VAL  -- current 16-bit LFSR value (updates every rising edge)
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity lfsr is
    generic (
        SEED : std_logic_vector(15 downto 0) := x"ACE1"
    );
    port (
        CLK : in  std_logic;
        VAL : out std_logic_vector(15 downto 0)
    );
end entity lfsr;

architecture Behavioral of lfsr is
    signal reg : std_logic_vector(15 downto 0) := x"ACE1";
begin
    VAL <= reg;

    process(CLK)
    begin
        if rising_edge(CLK) then
            -- Galois LFSR: shift left, feedback = XOR of taps 15,14,12,3
            reg <= reg(14 downto 0) &
                   (reg(15) xor reg(14) xor reg(12) xor reg(3));
        end if;
    end process;
end architecture Behavioral;
