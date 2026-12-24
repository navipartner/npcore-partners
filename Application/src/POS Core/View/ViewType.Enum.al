enum 6150755 "NPR View Type"
{
    #IF NOT BC17  
    Access = Internal;       
    #ENDIF
    Extensible = true;

    value(0; Uninitialized) { }
    value(1; Login) { }
    value(2; Sale) { }
    value(3; Payment) { }
    value(4; BalanceRegister) { }
    value(5; SplitBill) { }
    value(11; Locked) { }
    value(12; Restaurant) { }
}
