use strict;
use warnings;

# -------- register-------------
my %REG = (
    r0=>0,  r1=>1,  r2=>2,  r3=>3,  r4=>4,  r5=>5,
    r6=>6,  r7=>7,  r8=>8,  r9=>9,  r10=>10,
    r11=>11, fp=>11,         
    r12=>12, ip=>12,          
    r13=>13, sp=>13,        
    r14=>14, lr=>14,       
    r15=>15, pc=>15,         
);

# -----------inst op---------------------------
my %DP_OP = (
    and=>0,  eor=>1,  sub=>2,  rsb=>3,
    add=>4,  adc=>5,  sbc=>6,  rsc=>7,
    tst=>8,  teq=>9,  cmp=>10, cmn=>11,
    orr=>12, mov=>13, bic=>14, mvn=>15,
);

# -- Condition codes -------------------------------------------
my %COND = (
    eq=>0,  ne=>1,  cs=>2,  hs=>2,  cc=>3,  lo=>3,
    mi=>4,  pl=>5,  vs=>6,  vc=>7,  hi=>8,  ls=>9,
    ge=>10, lt=>11, gt=>12, le=>13, al=>14,
);

# -- Shift types -----------------------------------------------
my %SHIFT_TYPE = (lsl=>0, lsr=>1, asr=>2, ror=>3);


sub get_reg {
    my ($s) = @_;
    $s =~ s/^\s+|\s+$//g;
    return $REG{lc $s} // die "Unknown register: '$s'";
}

# cond
sub strip_cond {
    my ($s) = @_;
    $s = lc $s;
    for my $c (sort { length($b) <=> length($a) } keys %COND) {
        if ($s =~ s/$c$//) {
            return ($s, $COND{$c});
        }
    }
    return ($s, 14);
}

# register
sub parse_reglist {
    my ($s) = @_;
    $s =~ s/[{}\s]//g;
    my $bits = 0;
    for my $r (split /,/, $s) {
        $bits |= 1 << get_reg($r);
    }
    return $bits;
}

# imm8 + rotate------ [11:8]=rotate  [7:0]=imm8
sub encode_imm8rot {
    my ($val) = @_;
    $val &= 0xFFFFFFFF;
    for my $rot (0..15) {
        my $rot_bits = $rot * 2;
        my $rotated = (($val << $rot_bits) | ($val >> (32 - $rot_bits))) & 0xFFFFFFFF;
        if ($rotated <= 255) {
            return ($rot << 8) | $rotated;   
        }
    }
    die sprintf("Cannot encode 0x%08X as ARM imm8+rotate", $val);
}

# =============================================================
my @insns;
my %label_pc;
my $pc = 0;

while (<STDIN>) {
    chomp;
    s/\@.*//;
    s/^\s+|\s+$//g;
    next if /^$/;
    
    if (/^(\.?\w+):$/) {
        $label_pc{$1} = $pc;
        next;
    }

    if (/^\.word\s+(-?\d+)$/) {
        push @insns, { type=>'word', val=>$1+0, pc=>$pc };
        $pc += 4;
        next;
    }

    if(/^\.word\s+(\.?\w+)$/) {
        push @insns, { type=>'pool', sym=>$1, pc=>$pc };
        $pc += 4;
        next;
    }

    push @insns, { type=>'inst', text=>$_, pc=>$pc };
    $pc += 4;
}

# ============Encode instruction to 32-bit=================

printf "%-12s %-32s %s\n", "Machine Code", "Address", "Instruction";

for my $e (@insns) {
    my $cur_pc = $e->{pc};

    # .word 
    if ($e->{type} eq 'word') {
        my $v = $e->{val} & 0xFFFFFFFF;
        printf "0x%08X  // [0x%04X] .word %d\n", $v, $cur_pc, $e->{val};
        next;
    }

    if ($e->{type} eq 'pool') {
        printf "0x%08X  // [0x%04X] .word %s  <address TBD>\n",
               0, $cur_pc, $e->{sym};
        next;
    }

    # inst
    my $enc = eval { encode_inst($e->{text}, $cur_pc) };
    if ($@) {
        (my $err = $@) =~ s/ at .+line.+//s;
        printf "// ERROR    [0x%04X] %-30s  <- %s\n",
               $cur_pc, $e->{text}, $err;
    } else {
        printf "0x%08X  // [0x%04X] %s\n", $enc, $cur_pc, $e->{text};
    }
}

# =============================================================
sub encode_inst {
    my ($line, $cur_pc) = @_;

    my ($mraw, $rest) = split /\s+/, $line, 2;
    $rest //= '';
    $rest =~ s/^\s+|\s+$//g;

    my ($mnem, $cond) = strip_cond($mraw);

    # ------- UNSUPPORT: PUSH / POP / LDM / STM -------------
    if ($mnem eq 'push') {
        die "UNSUPPORTED: 'push' (op_class=10) -- run arm_convert.pl first";
    }
    if ($mnem eq 'pop') {
        die "UNSUPPORTED: 'pop' (op_class=10) -- run arm_convert.pl first";
    }
    if ($mnem =~ /^ldm(ia)?$/) {
        die "UNSUPPORTED: '$mnem' (op_class=10) -- run arm_convert.pl first";
    }
    if ($mnem =~ /^stm(ia)?$/) {
        die "UNSUPPORTED: '$mnem' (op_class=10) -- run arm_convert.pl first";
    }

    # ------------------ B / BL  label -------------------------
    if ($mnem eq 'b' || $mnem eq 'bl') {
        my $L   = ($mnem eq 'bl') ? 1 : 0;
        my $tgt = $label_pc{$rest} // die "Unknown label: '$rest'";

        my $off = ($tgt - ($cur_pc + 8)) >> 2;
        return ($cond<<28) | (5<<25) | ($L<<24) | ($off & 0x00FFFFFF);
    }

    # ---------- BX------------------------
    if ($mnem eq 'bx') {
        my $Rm = get_reg($rest);
        return ($cond<<28) | 0x012FFF10 | $Rm;
    }

    # -- LSL  Rd, Rm, #shift
    if ($mnem eq 'lsl') {
        my @ops = split /\s*,\s*/, $rest;
        my $Rd = get_reg($ops[0]);
        my $Rm = get_reg($ops[1]);
        $ops[2] =~ /^
        my $sh = $1 + 0;
        return ($cond<<28) | (0b1101<<21) | ($Rd<<12) | ($sh<<7) | (0b00<<5) | $Rm;
    }

    # -- LDR Rd, .Lxx--------

    if ($mnem eq 'ldr' && $rest =~ /^(\w+),\s*(\.?\w+)$/ && exists $label_pc{$2}) {
        my ($Rd, $label) = (get_reg($1), $label_pc{$2});
        my $off = $label - ($cur_pc + 8);
        my $U   = ($off >= 0) ? 1 : 0;
        $off    = abs($off);
        die "LDR literal offset > 4095" if $off > 4095;

        return ($cond<<28) | (0b010<<25) | (1<<24) | ($U<<23) | (1<<20) | (15<<16) | ($Rd<<12) | $off;
    }

    # -- LDR / STR  Rd, [Rn, #offset] -------------------------
    if ($mnem eq 'ldr' || $mnem eq 'str') {
        my $L = ($mnem eq 'ldr') ? 1 : 0;
        if ($rest =~ /^(\w+),\s*\[(\w+)(?:,\s*#(-?\d+))?\]$/) {
            my ($Rd, $Rn, $off) = (get_reg($1), get_reg($2), $3 // 0);
            my $U     = ($off >= 0) ? 1 : 0;
            my $abs_o = abs($off);
            die "LDR/STR offset > 4095" if $abs_o > 4095;
            return ($cond<<28) | (0b010<<25) | (1<<24) | ($U<<23) | ($L<<20)
                                | ($Rn<<16)  | ($Rd<<12) | $abs_o;
        }
        die "Cannot parse LDR/STR operands: '$rest'";
    }

    # -- ADD SUB MOV CMP -----------------
    if (exists $DP_OP{$mnem}) {
        my $op  = $DP_OP{$mnem};

        my $S   = ($mnem =~ /^(?:cmp|tst|teq|cmn)$/) ? 1 : 0;

        my @ops = split /\s*,\s*/, $rest;
        my $n   = scalar @ops;

        # CMP
        if ($S && $n == 2) {
            my $Rn = get_reg($ops[0]);
            if ($ops[1] =~ /^#(-?\d+)$/) {
                my $enc12 = encode_imm8rot($1 & 0xFFFFFFFF);
                return ($cond<<28) | (1<<25) | ($op<<21) | (1<<20) | ($Rn<<16) | $enc12;
            } else {
                my $Rm = get_reg($ops[1]);
                return ($cond<<28) | ($op<<21) | (1<<20) | ($Rn<<16) | $Rm;
            }
        }

        # MOV
        if (($mnem eq 'mov' || $mnem eq 'mvn') && $n == 2) {
            my $Rd = get_reg($ops[0]);
            if ($ops[1] =~ /^#(-?\d+)$/) {
                my $enc12 = encode_imm8rot($1 & 0xFFFFFFFF);
                return ($cond<<28) | (1<<25) | ($op<<21) | ($S<<20) | ($Rd<<12) | $enc12;
            } else {
                my $Rm = get_reg($ops[1]);
                return ($cond<<28) | ($op<<21) | ($S<<20) | ($Rd<<12) | $Rm;
            }
        }
#------------------------------
        if ($n == 3) {
            my $Rd = get_reg($ops[0]);
            my $Rn = get_reg($ops[1]);
            if ($ops[2] =~ /^#(-?\d+)$/) {
                my $enc12 = encode_imm8rot($1 & 0xFFFFFFFF);
                return ($cond<<28) | (1<<25) | ($op<<21) | ($S<<20)
                                   | ($Rn<<16) | ($Rd<<12) | $enc12;
            } else {
                my $Rm = get_reg($ops[2]);
                return ($cond<<28) | ($op<<21) | ($S<<20)
                                   | ($Rn<<16) | ($Rd<<12) | $Rm;
            }
        }

        die "Cannot parse DP instruction: '$line'";
    }

    die "Unknown mnemonic: '$mnem'";
}
