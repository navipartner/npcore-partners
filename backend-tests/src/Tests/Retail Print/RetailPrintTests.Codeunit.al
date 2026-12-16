codeunit 85189 "NPR Retail Print Tests"
{
    Subtype = Test;

    var
        _Initialized: Boolean;
        _POSUnit: Record "NPR POS Unit";
        _POSPaymentMethod: Record "NPR POS Payment Method";
        _POSSession: Codeunit "NPR POS Session";
        _POSStore: Record "NPR POS Store";
        _POSSetup: Record "NPR POS Setup";

    /*
        [Test]
        [TestPermissions(TestPermissions::Disabled)]
        procedure TestZebraMatrixPrint()
        var
            LibraryRPTemplateData: Codeunit "NPR Library - RP Template Data";
            Template: Text;
            TemplateHeader: Record "NPR RP Template Header";
            RetailJournalLine: Record "NPR Retail Journal Line";
            LabelManagement: Codeunit "NPR Label Management";
            RetailPrintHandler: Codeunit "NPR Retail Print Handler";
            Assert: Codeunit Assert;
            NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
            Item: Record Item;
        begin
            // [Given] A Zebra price label template is configured
            InitializeData();
            Template := LibraryRPTemplateData.ImportZebraMatrixPriceLabelTemplate();
            TemplateHeader.Get(Template);
            LibraryRPTemplateData.ConfigureReportSelection(Enum::"NPR Report Selection Type"::"Price Label", TemplateHeader);

            // [Given] Item in a retail journal line
            NPRLibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);
            Item.Description := 'Test item';
            Item."Description 2" := 'Test item description 2';
            Item."Vendor No." := 'Test Vendor No.';
            Item."Vendor Item No." := 'Test Vendor Item No.';
            Item."Unit Price" := 10;
            Item.Modify();
            RetailJournalLine.SelectRetailJournal(Format(CreateGuid()));
            RetailJournalLine.InitLine();
            RetailJournalLine.SetItem(Item."No.", '', '');
            RetailJournalLine.Validate("Quantity to Print", 5);
            RetailJournalLine.Barcode := 'STATIC_BARCODE';
            RetailJournalLine.Insert();
            RetailJournalLine.SetRecFilter();

            // [When] Printing a price label
            BindSubscription(RetailPrintHandler);
            LabelManagement.PrintRetailJournal(RetailJournalLine, Enum::"NPR Report Selection Type"::"Price Label".AsInteger());
            UnbindSubscription(RetailPrintHandler);

            // [Then] The output matches the expected printer control commands. 
            // The point with the test is: if any bytes in the output suddenly changes, you probably broke something. Deserialize the two base64s and compare bytes.
            Assert.AreEqual('XlhBXkNJMjdeRk84OCwyXkFRTl5GQjkxLDEsMCxDLDBeRkQxMC4wMCwtXkZTXkZPNzIsMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzcxLDM4XkJZMSwyLjAsMTheQkVOLDE4LE4sTl5GRFNUQVRJQ19CQVJDT0RFXkZTXkZPNCw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk83Miw5MV5BME4sMTksMTVeRkI5NSwxLDAsQywwXkZEU3RlbiBpbmZvXkZTXkZPNCwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXkZPMjU1LDJeQVFOXkZCOTEsMSwwLEMsMF5GRDEwLjAwLC1eRlNeRk8yMzksMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzIzOCwzOF5CWTEsMi4wLDE4XkJFTiwxOCxOLE5eRkRTVEFUSUNfQkFSQ09ERV5GU15GTzE3MSw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk8yMzksOTFeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRFN0ZW4gaW5mb15GU15GTzE3MSwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXkZPNDIzLDJeQVFOXkZCOTEsMSwwLEMsMF5GRDEwLjAwLC1eRlNeRk80MDcsMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzQwNiwzOF5CWTEsMi4wLDE4XkJFTiwxOCxOLE5eRkRTVEFUSUNfQkFSQ09ERV5GU15GTzMzOSw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk80MDcsOTFeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRFN0ZW4gaW5mb15GU15GTzMzOSwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXlhaXlhBXkNJMjdeRk84OCwyXkFRTl5GQjkxLDEsMCxDLDBeRkQxMC4wMCwtXkZTXkZPNzIsMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzcxLDM4XkJZMSwyLjAsMTheQkVOLDE4LE4sTl5GRFNUQVRJQ19CQVJDT0RFXkZTXkZPNCw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk83Miw5MV5BME4sMTksMTVeRkI5NSwxLDAsQywwXkZEU3RlbiBpbmZvXkZTXkZPNCwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXkZPMjU1LDJeQVFOXkZCOTEsMSwwLEMsMF5GRDEwLjAwLC1eRlNeRk8yMzksMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzIzOCwzOF5CWTEsMi4wLDE4XkJFTiwxOCxOLE5eRkRTVEFUSUNfQkFSQ09ERV5GU15GTzE3MSw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk8yMzksOTFeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRFN0ZW4gaW5mb15GU15GTzE3MSwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXkZPNDIzLDJeQVFOXkZCOTEsMSwwLEMsMF5GRDEwLjAwLC1eRlNeRk80MDcsMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzQwNiwzOF5CWTEsMi4wLDE4XkJFTiwxOCxOLE5eRkRTVEFUSUNfQkFSQ09ERV5GU15GTzMzOSw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk80MDcsOTFeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRFN0ZW4gaW5mb15GU15GTzMzOSwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXlhaXlhBXkNJMjdeRk84OCwyXkFRTl5GQjkxLDEsMCxDLDBeRkQxMC4wMCwtXkZTXkZPNzIsMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzcxLDM4XkJZMSwyLjAsMTheQkVOLDE4LE4sTl5GRFNUQVRJQ19CQVJDT0RFXkZTXkZPNCw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk83Miw5MV5BME4sMTksMTVeRkI5NSwxLDAsQywwXkZEU3RlbiBpbmZvXkZTXkZPNCwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXkZPMjU1LDJeQVFOXkZCOTEsMSwwLEMsMF5GRDEwLjAwLC1eRlNeRk8yMzksMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzIzOCwzOF5CWTEsMi4wLDE4XkJFTiwxOCxOLE5eRkRTVEFUSUNfQkFSQ09ERV5GU15GTzE3MSw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk8yMzksOTFeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRFN0ZW4gaW5mb15GU15GTzE3MSwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXkZPNDIzLDJeQVFOXkZCOTEsMSwwLEMsMF5GRDEwLjAwLC1eRlNeRk80MDcsMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzQwNiwzOF5CWTEsMi4wLDE4XkJFTiwxOCxOLE5eRkRTVEFUSUNfQkFSQ09ERV5GU15GTzMzOSw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk80MDcsOTFeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRFN0ZW4gaW5mb15GU15GTzMzOSwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXlhaXlhBXkNJMjdeRk84OCwyXkFRTl5GQjkxLDEsMCxDLDBeRkQxMC4wMCwtXkZTXkZPNzIsMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzcxLDM4XkJZMSwyLjAsMTheQkVOLDE4LE4sTl5GRFNUQVRJQ19CQVJDT0RFXkZTXkZPNCw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk83Miw5MV5BME4sMTksMTVeRkI5NSwxLDAsQywwXkZEU3RlbiBpbmZvXkZTXkZPNCwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXkZPMjU1LDJeQVFOXkZCOTEsMSwwLEMsMF5GRDEwLjAwLC1eRlNeRk8yMzksMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzIzOCwzOF5CWTEsMi4wLDE4XkJFTiwxOCxOLE5eRkRTVEFUSUNfQkFSQ09ERV5GU15GTzE3MSw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk8yMzksOTFeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRFN0ZW4gaW5mb15GU15GTzE3MSwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXkZPNDIzLDJeQVFOXkZCOTEsMSwwLEMsMF5GRDEwLjAwLC1eRlNeRk80MDcsMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzQwNiwzOF5CWTEsMi4wLDE4XkJFTiwxOCxOLE5eRkRTVEFUSUNfQkFSQ09ERV5GU15GTzMzOSw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk80MDcsOTFeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRFN0ZW4gaW5mb15GU15GTzMzOSwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXlhaXlhBXkNJMjdeRk84OCwyXkFRTl5GQjkxLDEsMCxDLDBeRkQxMC4wMCwtXkZTXkZPNzIsMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzcxLDM4XkJZMSwyLjAsMTheQkVOLDE4LE4sTl5GRFNUQVRJQ19CQVJDT0RFXkZTXkZPNCw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk83Miw5MV5BME4sMTksMTVeRkI5NSwxLDAsQywwXkZEU3RlbiBpbmZvXkZTXkZPNCwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXkZPMjU1LDJeQVFOXkZCOTEsMSwwLEMsMF5GRDEwLjAwLC1eRlNeRk8yMzksMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzIzOCwzOF5CWTEsMi4wLDE4XkJFTiwxOCxOLE5eRkRTVEFUSUNfQkFSQ09ERV5GU15GTzE3MSw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk8yMzksOTFeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRFN0ZW4gaW5mb15GU15GTzE3MSwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXkZPNDIzLDJeQVFOXkZCOTEsMSwwLEMsMF5GRDEwLjAwLC1eRlNeRk80MDcsMjJeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRE1hdGVyaWFsZV5GU15GTzQwNiwzOF5CWTEsMi4wLDE4XkJFTiwxOCxOLE5eRkRTVEFUSUNfQkFSQ09ERV5GU15GTzMzOSw3NF5BME4sMTksMTVeRkIyMzEsMSwwLEMsMF5GRFRlc3QgaXRlbSBkZXNjcmlwdGlvbiBeRlNeRk80MDcsOTFeQTBOLDE5LDE1XkZCOTUsMSwwLEMsMF5GRFN0ZW4gaW5mb15GU15GTzMzOSwxMDheQTBOLDE5LDE1XkZCMjMxLDEsMCxDLDBeRkRURVNUIFZFTkRPUiBOTy5UZXN0IFZlXkZTXlha',
                            RetailPrintHandler.GetPrintJobBase64(),
                            'Breaking change in zebra label print job');
        end;
    */

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TestEpsonLinePrint()
    var
        LibraryRPTemplateData: Codeunit "NPR Library - RP Template Data";
        Template: Text;
        TemplateHeader: Record "NPR RP Template Header";
        POSSale: Codeunit "NPR POS Sale";
        RetailPrintHandler: Codeunit "NPR Retail Print Handler";
        Assert: Codeunit Assert;
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        Item: Record Item;
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        SaleEnded: Boolean;
        POSEntry: Record "NPR POS Entry";
        POSEntryManagement: Codeunit "NPR POS Entry Management";
    begin
        // [Given] An epson receipt template is configured
        InitializeData();
        Template := LibraryRPTemplateData.ImportEpsonReceiptTemplate();
        TemplateHeader.Get(Template);
        LibraryRPTemplateData.ConfigureReportSelection(Enum::"NPR Report Selection Type"::"Sales Receipt (POS Entry)", TemplateHeader);

        // [Given] A finished POS entry
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        NPRLibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);
        Item.Description := 'Test item';
        Item."Description 2" := 'Test item description 2';
        Item."Unit Price" := 10;
        Item.Modify();
        NPRLibraryPOSMock.CreateItemLine(_POSSession, Item."No.", 1);
        _POSPaymentMethod.Description := 'Test payment method';
        _POSPaymentMethod.Modify();
        SaleEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethod.Code, 10, '');
        Assert.IsTrue(SaleEnded, 'Sale ended');

        // [When] Printing a receipt
        POSEntry.FindLast();
        BindSubscription(RetailPrintHandler);
        POSEntryManagement.PrintEntry(POSEntry, false);
        UnbindSubscription(RetailPrintHandler);

        // [Then] The output matches the expected printer control commands. 
        // The point with the test is: if any bytes in the output suddenly changes, you probably broke something. Deserialize the two base64s and compare bytes.
        Assert.AreEqual('G0AbdBAbYTAKG2EwHSEAG00wICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgChthMB0hABtNMF9fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fXwobYTAdIQAbTTAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAKG2EwHSEAG00wX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fChthMB0hABtNMCAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIAobYTAdIQAbTTBUZXN0IGl0ZW0gICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAKG2EwHSEAG00wICAxeCAgICAgICAgICAgICAbYTAdIQAbTTAgICAgICAgMTAuMDAbYTAdIQAbTTAgICAgICAxMC4wMAobYTAdIQAbTTBfX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX18KG2EwHSEAG00wICAgICAgICAgICAgICAgICAgICAgG2EwHSEAG00wICAgICAgICAgICAgICAgICAyLjAwChthMB0hABtNMF9fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fX19fXwobYTAdIQAbTTAgICAgICAgICAgICAgICAgICAgICAbRTEbYTAdIQAbTTAgICAgICAgICAgICAgICAgMTAuMDAbRTAKG2EwHSEAG00wVGVzdCBwYXltZW50IG1ldGhvZCAgG2EwHSEAG00wICAgICAgICAgICAgICAgIDEwLjAwChthMB0hABtNMCAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIAobYTEddwIdaCgda0kRe0JCQVJDT0RFVkFMVUUxMjNCQVJDT0RFVkFMVUUxMjMKChthMR0hABtNMElOIENBU0UgWU9VIE5FRUQgVE8gRVhDSEFOR0UgVEhFIElURU0KG2ExHSEAG00wV0lUSElOIDE1IERBWVMgT0YgUFVSQ0hBU0UKG2ExHSEAG00wKioqKioqChthMR0hABtNMAodVkID',
                        RetailPrintHandler.GetPrintJobBase64(),
                        'Breaking change in print job');
    end;

    /*
        [Test]
        [TestPermissions(TestPermissions::Disabled)]
        procedure TestHTTPRetailJournalPrint()
        var
            PrintJobKeyValue: Record "NPR Print Job Key Value";
            TmpRetailJournalLine: Record "NPR Retail Journal Line" temporary;
            LibraryRPTemplateData: Codeunit "NPR Library - RP Template Data";
            Template: Text;
            TemplateHeader: Record "NPR RP Template Header";
            LabelManagement: Codeunit "NPR Label Management";
            RetailPrintHandler: Codeunit "NPR Retail Print Handler";
            Assert: Codeunit Assert;
            NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
            Item: Record Item;
            RJLNo: Text;
            PrintJobId: Guid;
            PrintRetJnlHTTPLabel: Codeunit "NPR Print RetJnl HTTP Label";
        begin
            // [Given] A price label template is configured
            InitializeData();
            Template := LibraryRPTemplateData.ImportZebraMatrixPriceLabelTemplate();
            TemplateHeader.Get(Template);
            LibraryRPTemplateData.ConfigureReportSelection(Enum::"NPR Report Selection Type"::"Price Label", TemplateHeader);

            // [Given] A temp retail journal line buffer
            NPRLibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);
            Item."Unit Price" := 10;
            Item.Modify();
            RJLNo := Format(CreateGuid());
            PrintJobId := CreateGuid();
            TmpRetailJournalLine.SelectRetailJournal(RJLNo);
            TmpRetailJournalLine.InitLine();
            TmpRetailJournalLine.SetItem(Item."No.", '', '');
            TmpRetailJournalLine.Validate("Quantity to Print", 5);
            TmpRetailJournalLine."Print Job ID" := PrintJobId;
            TmpRetailJournalLine.Insert();
            TmpRetailJournalLine.InitLine();
            TmpRetailJournalLine.SetItem(Item."No.", '', '');
            TmpRetailJournalLine.Validate("Quantity to Print", 2);
            TmpRetailJournalLine."Print Job ID" := PrintJobId;
            TmpRetailJournalLine.Insert();

            TmpRetailJournalLine.SetRange("No.", RJLNo);

            // [When] Starting a manual HTTP print job
            PrintRetJnlHTTPLabel.Run(TmpRetailJournalLine);

            // [Then] Then print job is created as a blob we can handle ourselves
            PrintJobKeyValue.SetRange("Print Key", PrintJobId);
            Assert.IsTrue(PrintJobKeyValue.FindFirst(), 'Print job key value not created');
            Assert.IsTrue(PrintJobKeyValue."Print Job".HasValue(), 'Print job does not contain data');
        end;
    */

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GenerateQRCodePng_EachErrorCorrectionLevelGivesADifferentCode()
    var
        BarcodeFontProviderMgt: Codeunit "NPR Barcode Font Provider Mgt.";
        Assert: Codeunit Assert;
        ECCLevels: List of [Text];
        QRCodes: List of [Text];
        ECCLevel: Text;
        QRCodeBase64: Text;
    begin
        // [SCENARIO] Customer extensions pass their own error correction letter, and each letter must reach the QR generator
        // [GIVEN] The 4 error correction letters
        ECCLevels.Add('L');
        ECCLevels.Add('M');
        ECCLevels.Add('Q');
        ECCLevels.Add('H');

        // [WHEN] The same text is encoded with each letter
        // [THEN] No two letters give the same QR code
        foreach ECCLevel in ECCLevels do begin
            QRCodeBase64 := BarcodeFontProviderMgt.GenerateQRCodePng('MEMBERCARD-0001', ECCLevel, 2);
            Assert.IsFalse(QRCodes.Contains(QRCodeBase64), StrSubstNo('Error correction level %1 gives the same QR code as another level', ECCLevel));
            QRCodes.Add(QRCodeBase64);
        end;
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GenerateQRCodePng_PixelsPerModuleSetsTheImageSize()
    var
        BarcodeFontProviderMgt: Codeunit "NPR Barcode Font Provider Mgt.";
        Assert: Codeunit Assert;
        SmallWidth: Integer;
        LargeWidth: Integer;
    begin
        // [SCENARIO] MPOS and some customer reports ask for 5 pixels per module, the RS fiscal bill asks for 2
        // [WHEN] The same text is encoded with 2 and with 5 pixels per module
        SmallWidth := GetPngWidth(BarcodeFontProviderMgt.GenerateQRCodePng('ORDER-1001', 'H', 2));
        LargeWidth := GetPngWidth(BarcodeFontProviderMgt.GenerateQRCodePng('ORDER-1001', 'H', 5));

        // [THEN] The image with 5 pixels per module is wider
        Assert.IsTrue(LargeWidth > SmallWidth, StrSubstNo('Width with 5 pixels per module is %1, with 2 pixels per module %2', LargeWidth, SmallWidth));

        // [THEN] The obsolete procedure that customer reports still call gives the same QR code
        Assert.AreEqual(LargeWidth, GetPngWidth(BarcodeFontProviderMgt.GenerateQRCodeAZ('ORDER-1001', 'H', 'UTF8', true, true, 5)), 'GenerateQRCodeAZ must pass its text, error correction level and pixel size on to GenerateQRCodePng');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DigitalReceiptQRCode_BuiltInBC()
    var
        BarcodeFontProviderMgt: Codeunit "NPR Barcode Font Provider Mgt.";
        POSActionQRViewDigRcptB: Codeunit "NPR POS Action QRViewDigRcpt B";
        Assert: Codeunit Assert;
        QRCodeBase64: Text;
    begin
        // [SCENARIO] The digital receipt QR no longer calls the Azure Function
        // [WHEN] The digital receipt QR is generated
        QRCodeBase64 := POSActionQRViewDigRcptB.GenerateQRCode('https://receipts.example.com/r/123');

        // [THEN] It is a base64 PNG of the receipt link at 2 pixels per module
        Assert.IsTrue(IsBase64Png(QRCodeBase64), 'The digital receipt QR must be a base64 PNG');
        Assert.AreEqual(GetPngWidth(BarcodeFontProviderMgt.GenerateQRCodePng('https://receipts.example.com/r/123', 'M', 2)), GetPngWidth(QRCodeBase64), 'The digital receipt QR must encode the receipt link at 2 pixels per module');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GenerateQRCodePng_PixelsPerModuleAboveBCMaximumIsCappedAt10()
    var
        BarcodeFontProviderMgt: Codeunit "NPR Barcode Font Provider Mgt.";
        Assert: Codeunit Assert;
        WidthAt1: Integer;
        WidthAt50: Integer;
    begin
        // [SCENARIO] BC's QR encoder accepts 1 to 10 pixels per module; the Azure Function accepted more, so a larger value from another app must still give a QR code
        // [GIVEN] The width of the same text at 1 pixel per module
        WidthAt1 := GetPngWidth(BarcodeFontProviderMgt.GenerateQRCodePng('ORDER-1001', 'H', 1));

        // [WHEN] The caller asks for 50 pixels per module
        WidthAt50 := GetPngWidth(BarcodeFontProviderMgt.GenerateQRCodePng('ORDER-1001', 'H', 50));

        // [THEN] The QR code is generated at exactly 10 pixels per module
        Assert.AreEqual(10 * WidthAt1, WidthAt50, 'A pixel size above 10 must be capped at 10');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GenerateQRCodeAZ_EmptyTextOverwritesThePreviousCardsQRCode()
    var
        BarcodeFontProviderMgt: Codeunit "NPR Barcode Font Provider Mgt.";
        Base64Convert: Codeunit "Base64 Convert";
        TempBlob: Codeunit "Temp Blob";
        Assert: Codeunit Assert;
        QRCodeInStream: InStream;
        QRCodeOutStream: OutStream;
    begin
        // [SCENARIO] Customer member card reports pass the card number without a blank check and reuse one Temp Blob for every card in a print run
        // [GIVEN] The Temp Blob still holds the previous card's QR code
        TempBlob.CreateOutStream(QRCodeOutStream);
        QRCodeOutStream.WriteText('QR code of the previous member card');

        // [WHEN] A card without an external card number is printed into the same Temp Blob
        TempBlob.CreateOutStream(QRCodeOutStream);
        Base64Convert.FromBase64(BarcodeFontProviderMgt.GenerateQRCodeAZ('', 'H', 'UTF8', true, true, 2), QRCodeOutStream);

        // [THEN] No error is raised and the card gets a blank image, not the previous card's QR code
        TempBlob.CreateInStream(QRCodeInStream);
        Assert.AreEqual(1, GetPngWidth(Base64Convert.ToBase64(QRCodeInStream)), 'A card without a number must get the blank image, not the previous card''s QR code');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GenerateQRCodePng_EncodesUtf8WithAQuietZone()
    var
        BarcodeFontProviderMgt: Codeunit "NPR Barcode Font Provider Mgt.";
        Assert: Codeunit Assert;
        AsciiWidth: Integer;
    begin
        // [SCENARIO] MPOS and Emergency mPOS setup QR codes carry company, user and password text with æøå, and printed codes need a margin to scan
        // [WHEN] 4 ASCII letters are encoded at error correction H and 1 pixel per module
        AsciiWidth := GetPngWidth(BarcodeFontProviderMgt.GenerateQRCodePng('aaaa', 'H', 1));

        // [THEN] The 21-module code has a 4-module quiet zone on each side
        Assert.AreEqual(29, AsciiWidth, 'A version 1 code must have a 4-module quiet zone on each side');

        // [WHEN] 4 Danish letters are encoded the same way
        // [THEN] They take 8 bytes as UTF-8, more than version 1 holds at H, so the code is larger
        Assert.IsTrue(GetPngWidth(BarcodeFontProviderMgt.GenerateQRCodePng('ææææ', 'H', 1)) > AsciiWidth, 'Non-ASCII text must be encoded as UTF-8');
    end;

    local procedure IsBase64Png(QRCodeBase64: Text): Boolean
    begin
        exit(QRCodeBase64.StartsWith('iVBORw0KGgo'));
    end;

    local procedure GetPngWidth(QRCodeBase64: Text) Width: Integer
    var
        Base64Convert: Codeunit "Base64 Convert";
        TempBlob: Codeunit "Temp Blob";
        PngInStream: InStream;
        PngOutStream: OutStream;
        PngByte: Byte;
        i: Integer;
    begin
        TempBlob.CreateOutStream(PngOutStream);
        Base64Convert.FromBase64(QRCodeBase64, PngOutStream);
        TempBlob.CreateInStream(PngInStream);
        for i := 1 to 16 do
            PngInStream.Read(PngByte);
        for i := 1 to 4 do begin
            PngInStream.Read(PngByte);
            Width := Width * 256 + PngByte;
        end;
    end;

    procedure InitializeData()
    var
        POSPostingProfile: Record "NPR POS Posting Profile";
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        UserSetup: Record "User Setup";
    begin
        //Clean any previous mock session
        _POSSession.ClearAll();
        Clear(_POSSession);

        if not _Initialized then begin
            NPRLibraryPOSMasterData.CreatePOSSetup(_POSSetup);
            NPRLibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
            NPRLibraryPOSMasterData.CreatePOSStore(_POSStore, POSPostingProfile.Code);
            NPRLibraryPOSMasterData.CreatePOSUnit(_POSUnit, _POSStore.Code, POSPostingProfile.Code);
            NPRLibraryPOSMasterData.CreatePOSPaymentMethod(_POSPaymentMethod, _POSPaymentMethod."Processing Type"::CASH, '', false);

            if UserSetup.Get(UserId) then;
            UserSetup."User ID" := UserId;
            UserSetup."NPR POS Unit No." := _POSUnit."No.";
            if not UserSetup.Insert() then
                UserSetup.Modify();

            _Initialized := true;
        end;

        Commit();
    end;
}