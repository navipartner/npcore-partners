codeunit 87011 "NPR Prop Random Generators"
{
    Access = Internal;

    // Boundary-biased generators and action-trace recorder for AL property-based tests.
    // All randomness flows through AL's Random(), so `al-runner --seed <seed>` replays any
    // failing trial deterministically with full action-by-action diagnostics.

    var
        _Trace: TextBuilder;
        _StepNo: Integer;
        _Seeded: Boolean;
        _RngState1: BigInteger;
        _RngState2: BigInteger;

    /// <summary>
    /// Captures a deterministic seed from al-runner's `--seed` via Randomize() before any
    /// Microsoft Library-* helper can call Randomize(1) and overwrite AL's global RNG.
    /// Every subsequent draw uses L'Ecuyer's 1988 combined prime-modulus generator in
    /// _RngState1/_RngState2 so low bits and power-of-two moduli (NextBool, PickInt(1, 4))
    /// have no short period or cross-draw correlation.
    /// </summary>
    procedure InitFromRunnerSeed()
    var
        InitialDraw: BigInteger;
    begin
        Randomize();
        InitialDraw := Random(2147483561);
        _RngState1 := (InitialDraw mod 2147483562L) + 1L;
        _RngState2 := ((InitialDraw * 48271L + 12345L) mod 2147483398L) + 1L;
        _Seeded := true;
    end;

    local procedure NextRaw(MaxVal: Integer): Integer
    var
        Combined: BigInteger;
        ResultVal: BigInteger;
    begin
        if MaxVal <= 1 then
            exit(1);
        if not _Seeded then
            InitFromRunnerSeed();

        // L'Ecuyer (1988) combined MLCG (prime moduli 2147483563 and 2147483399, period ~2.3e18).
        // Max intermediate product is 2147483562 * 40014 ~= 8.59e13 << 9.22e18 (BigInteger max).
        _RngState1 := (_RngState1 * 40014L) mod 2147483563L;
        _RngState2 := (_RngState2 * 40692L) mod 2147483399L;
        Combined := _RngState1 - _RngState2;
        if Combined < 1L then
            Combined += 2147483562L;
        ResultVal := (Combined mod MaxVal) + 1L;
        exit(ResultVal);
    end;

    procedure NextUniqueTag(): Code[10]
    begin
        exit(CopyStr(Format(NextRaw(99999999)), 1, 10));
    end;

    procedure ResetTrace(TrialNo: Integer; ScenarioSummary: Text)
    begin
        Clear(_Trace);
        _StepNo := 0;
        _Trace.AppendLine(StrSubstNo('Trial #%1: %2', TrialNo, ScenarioSummary));
    end;

    procedure LogStep(StepDescription: Text)
    begin
        _StepNo += 1;
        _Trace.AppendLine(StrSubstNo('  [%1] %2', _StepNo, StepDescription));
    end;

    procedure FormatTrace(): Text
    begin
        exit(_Trace.ToText());
    end;

    procedure PickInt(MinVal: Integer; MaxVal: Integer): Integer
    begin
        if MaxVal <= MinVal then
            exit(MinVal);
        exit(MinVal + NextRaw(MaxVal - MinVal + 1) - 1);
    end;

    procedure ChancePct(Percent: Integer): Boolean
    begin
        if Percent <= 0 then
            exit(false);
        if Percent >= 100 then
            exit(true);
        exit(NextRaw(100) <= Percent);
    end;

    procedure NextBool(): Boolean
    begin
        exit(NextRaw(2) = 1);
    end;

    procedure NextDecimal(MinVal: Decimal; MaxVal: Decimal; Decimals: Integer): Decimal
    var
        Scale: Decimal;
        SpanInt: Integer;
        ResultVal: Decimal;
    begin
        if MaxVal <= MinVal then
            exit(Round(MinVal, Power(10, -Decimals)));
        Scale := Power(10, Decimals);
        SpanInt := Round((MaxVal - MinVal) * Scale, 1);
        if SpanInt <= 0 then
            exit(Round(MinVal, Power(10, -Decimals)));
        if SpanInt > 1000000000 then
            SpanInt := 1000000000;
        ResultVal := MinVal + (NextRaw(SpanInt + 1) - 1) / Scale;
        exit(Round(ResultVal, Power(10, -Decimals)));
    end;

    /// <summary>
    /// Generates edge-biased retail unit prices: penny prices, rounding traps (0.33, 0.99, 9.95, 19.99),
    /// round numbers, high-value items, and uniform random prices.
    /// </summary>
    procedure NextUnitPrice(AllowZero: Boolean): Decimal
    var
        Roll: Integer;
    begin
        if AllowZero and ChancePct(8) then
            exit(0);

        Roll := NextRaw(100);
        case true of
            Roll <= 8:
                exit(0.01);
            Roll <= 14:
                exit(0.03);
            Roll <= 20:
                exit(0.33);
            Roll <= 26:
                exit(0.99);
            Roll <= 32:
                exit(1.00);
            Roll <= 38:
                exit(9.95);
            Roll <= 44:
                exit(19.99);
            Roll <= 50:
                exit(99.99);
            Roll <= 56:
                exit(100.00);
            Roll <= 62:
                exit(999.95);
            Roll <= 78:
                exit(NextDecimal(0.05, 50.00, 2));
            Roll <= 92:
                exit(NextDecimal(50.00, 500.00, 2));
            else
                exit(NextDecimal(500.00, 5000.00, 2));
        end;
    end;

    /// <summary>
    /// Generates positive item quantities biased toward single units, small mix/tier counts,
    /// fractional weights, and multi-unit baskets (stays safely inside POS Sale Line MaxValue = 99.999).
    /// </summary>
    procedure NextPositiveQuantity(AllowFractional: Boolean): Decimal
    var
        Roll: Integer;
    begin
        Roll := NextRaw(100);
        if AllowFractional and (Roll <= 22) then
            case NextRaw(5) of
                1:
                    exit(0.25);
                2:
                    exit(0.333);
                3:
                    exit(0.5);
                4:
                    exit(1.5);
                else
                    exit(NextDecimal(0.1, 9.95, 2));
            end;

        case true of
            Roll <= 38:
                exit(1);
            Roll <= 55:
                exit(2);
            Roll <= 68:
                exit(3);
            Roll <= 78:
                exit(PickInt(4, 6));
            Roll <= 90:
                exit(PickInt(7, 15));
            else
                exit(PickInt(16, 40));
        end;
    end;

    procedure NextSignedQuantity(AllowFractional: Boolean; NegativeChancePct: Integer): Decimal
    var
        Qty: Decimal;
    begin
        Qty := NextPositiveQuantity(AllowFractional);
        if ChancePct(NegativeChancePct) then
            exit(-Qty);
        exit(Qty);
    end;

    /// <summary>
    /// Generates boundary-biased discount percentages in [0, 100], including 0, 0.01, 33.33, 50, 99.99, 100.
    /// </summary>
    procedure NextDiscountPct(): Decimal
    var
        Roll: Integer;
    begin
        Roll := NextRaw(100);
        case true of
            Roll <= 8:
                exit(0);
            Roll <= 16:
                exit(0.01);
            Roll <= 24:
                exit(5);
            Roll <= 32:
                exit(10);
            Roll <= 40:
                exit(25);
            Roll <= 48:
                exit(33.33);
            Roll <= 56:
                exit(50);
            Roll <= 64:
                exit(75);
            Roll <= 72:
                exit(99.99);
            Roll <= 80:
                exit(100);
            else
                exit(NextDecimal(0.5, 99.5, 2));
        end;
    end;

    /// <summary>
    /// Generates edge-biased discount/deal amounts including values below, equal to, and above ReferenceAmount
    /// so property tests stress clamping and rejection paths too.
    /// </summary>
    procedure NextFuzzyAmount(ReferenceAmount: Decimal): Decimal
    var
        BaseAmt: Decimal;
        Roll: Integer;
    begin
        BaseAmt := Abs(ReferenceAmount);
        if BaseAmt < 0.01 then
            BaseAmt := 10;

        Roll := NextRaw(100);
        case true of
            Roll <= 10:
                exit(0);
            Roll <= 20:
                exit(0.01);
            Roll <= 32:
                exit(Round(BaseAmt * 0.25, 0.01));
            Roll <= 44:
                exit(Round(BaseAmt * 0.5, 0.01));
            Roll <= 56:
                exit(Round(BaseAmt * 0.99, 0.01));
            Roll <= 68:
                exit(Round(BaseAmt, 0.01));
            Roll <= 80:
                exit(Round(BaseAmt * 1.25, 0.01));
            Roll <= 90:
                exit(Round(BaseAmt * 2.5, 0.01));
            else
                exit(NextDecimal(0.01, BaseAmt * 1.5, 2));
        end;
    end;

    /// <summary>
    /// Generates realistic European/global VAT rates including zero-rated and fractional rates.
    /// </summary>
    procedure NextVatPct(): Decimal
    begin
        case NextRaw(7) of
            1:
                exit(0);
            2:
                exit(5);
            3:
                exit(7);
            4:
                exit(12.5);
            5:
                exit(19);
            6:
                exit(21);
            else
                exit(25);
        end;
    end;

    procedure NextRoundingPrecision(): Decimal
    begin
        case NextRaw(5) of
            1:
                exit(0.01);
            2:
                exit(0.05);
            3:
                exit(0.10);
            4:
                exit(0.50);
            else
                exit(1.00);
        end;
    end;
}
