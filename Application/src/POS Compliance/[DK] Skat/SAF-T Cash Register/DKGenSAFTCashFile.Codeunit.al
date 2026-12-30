codeunit 6184670 "NPR DK Gen. SAF-T Cash File"
{
    Access = Internal;
    TableNo = "NPR DK SAF-T Cash Export Line";

    trigger OnRun()
    var
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
    begin
        Rec.LockTable();
        Rec.Validate("Server Instance ID", ServiceInstanceId());
        Rec.Validate("Session ID", SessionId());
        Rec.Validate("Created Date/Time", 0DT);
        Rec.Validate("No. Of Retries", 3);
        Rec.Modify();
        Commit();

        if GuiAllowed() then
            Window.Open(
                '#1#################################\\' +
                '@2@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@');

        CompanyInformation.Get();
        SAFTExportHeader.Get(Rec.ID);
        ExportHeader(SAFTExportHeader);
        ExportCompanyInfo(Rec);
        if GuiAllowed() then
            Window.Close();
        FinalizeExport(Rec, SAFTExportHeader);
    end;

    local procedure ExportHeader(SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header")
    var
        GeneralLedgerSetup: Record "General Ledger Setup";
        BaseAppId: Codeunit "BaseApp ID";
        GeneratingHeaderTxt: Label 'Generating XML header element...';
        BusinessCentralNameLbl: Label 'Microsoft Dynamics 365 Business Central';
        MicrosoftLbl: Label 'Microsoft';
        Info: ModuleInfo;
    begin
        SAFTXMLHelper.Initialize();

        if GuiAllowed() then
            Window.Update(1, GeneratingHeaderTxt);

        SAFTXMLHelper.AddNewXMLNode('header', '');

        if Date2DMY(SAFTExportHeader."Starting Date", 3) = Date2DMY(SAFTExportHeader."Ending Date", 3) then
            SAFTXMLHelper.AppendXMLNode('fiscalYear', Format(Date2DMY(SAFTExportHeader."Starting Date", 3)))
        else
            SAFTXMLHelper.AppendXMLNode('fiscalYear',
                StrSubstNo('%1-%2', Format(Date2DMY(SAFTExportHeader."Starting Date", 3)), Format(Date2DMY(SAFTExportHeader."Ending Date", 3))));

        SAFTXMLHelper.AppendXMLNode('startDate', FormatDate(SAFTExportHeader."Starting Date"));
        SAFTXMLHelper.AppendXMLNode('endDate', FormatDate(SAFTExportHeader."Ending Date"));

        GeneralLedgerSetup.Get();
        SAFTXMLHelper.AppendXMLNode('curCode', GeneralLedgerSetup."LCY Code");

        SAFTXMLHelper.AppendXMLNode('dateCreated', FormatDate(Today()));
        SAFTXMLHelper.AppendXMLNode('timeCreated', Format(Time, 0, 9));

        SAFTXMLHelper.AppendXMLNode('softwareDesc', BusinessCentralNameLbl);

        NavApp.GetModuleInfo(BaseAppId.Get(), Info);
        SAFTXMLHelper.AppendXMLNode('softwareVersion', Format(Info.DataVersion.Major));

        SAFTXMLHelper.AppendXMLNode('softwareCompanyName', MicrosoftLbl);
        SAFTXMLHelper.AppendXMLNode('auditfileVersion', '1.0');
        SAFTXMLHelper.AppendXMLNode('eaderComment', SAFTExportHeader."Header Comment");
        SAFTXMLHelper.AppendXMLNode('userID', CopyStr(UserId(), 1, 35));

        ExportAuditFileSender();

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportAuditFileSender()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        Vendor: Record Vendor;
        GeneratingAuditFileSenderLbl: Label 'Generating XML Audit File Sender element...';
    begin
        DKFiscalizationSetup.Get();
        if DKFiscalizationSetup."SAF-T Audit File Sender" = '' then
            exit;

        Vendor.Get(DKFiscalizationSetup."SAF-T Audit File Sender");

        if GuiAllowed() then
            Window.Update(1, GeneratingAuditFileSenderLbl);

        SAFTXMLHelper.AddNewXMLNode('auditfileSender', '');

        SAFTXMLHelper.AppendXMLNode('companyIdent', Vendor."VAT Registration No.");
        SAFTXMLHelper.AppendXMLNode('companyName', CombineWithSpace(Vendor.Name, Vendor."Name 2", 100));

        if Vendor."VAT Registration No." <> '' then begin
            SAFTXMLHelper.AppendXMLNode('taxRegistrationCountry', GetCountryISOCode(Vendor."Country/Region Code"));
            SAFTXMLHelper.AppendXMLNode('taxRegIdent', FormatVATRegNo(Vendor."VAT Registration No."));
        end;

        ExportAddress(
            'streetAddress', CombineWithSpace(Vendor.Address, Vendor."Address 2", 0),
            Vendor.City, Vendor."Post Code", Vendor.County, GetCountryISOCode(Vendor."Country/Region Code"));
        ExportAddress(
            'postalAddress', CombineWithSpace(Vendor.Address, Vendor."Address 2", 0),
            Vendor.City, Vendor."Post Code", Vendor.County, GetCountryISOCode(Vendor."Country/Region Code"));

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportCompanyInfo(SAFTExportLine: Record "NPR DK SAF-T Cash Export Line")
    var
        POSStore: Record "NPR POS Store";
        GeneratingCompanyInfoLbl: Label 'Generating XML Company element...';
    begin
        if GuiAllowed() then
            Window.Update(1, GeneratingCompanyInfoLbl);

        SAFTXMLHelper.AddNewXMLNode('company', '');

        SAFTXMLHelper.AppendXMLNode('companyIdent', CompanyInformation."VAT Registration No.");
        SAFTXMLHelper.AppendXMLNode('companyName', CombineWithSpace(CompanyInformation.Name, CompanyInformation."Name 2", 100));
        SAFTXMLHelper.AppendXMLNode('taxRegistrationCountry', GetCountryISOCode(CompanyInformation."Country/Region Code"));
        SAFTXMLHelper.AppendXMLNode('taxRegIdent', FormatVATRegNo(CompanyInformation."VAT Registration No."));

        ExportAddress(
            'streetAddress', CombineWithSpace(CompanyInformation.Address, CompanyInformation."Address 2", 0),
            CompanyInformation.City, CompanyInformation."Post Code", CompanyInformation.County, GetCountryISOCode(CompanyInformation."Country/Region Code"));
        ExportAddress(
            'postalAddress', CombineWithSpace(CompanyInformation.Address, CompanyInformation."Address 2", 0),
            CompanyInformation.City, CompanyInformation."Post Code", CompanyInformation.County, GetCountryISOCode(CompanyInformation."Country/Region Code"));

        ExportBusinessPartners();
        ExportChartOfAccounts();
        AddVATCodeDetailsNode();
        ExportPeriods(SAFTExportLine);
        ExportSalespersons();
        ExportItems();
        AddBasicsNode();

        ExportLocations(POSStore, SAFTExportLine, true, true);

        ExportRegisteredVATCodes();
        ExportRegisteredArticles();
        ExportRegisteredBasics();
        ExportSystemEmployee(SAFTExportLine);

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportAddress(AddressType: Text; StreetName: Text; City: Text; PostalCode: Text; County: Text; Country: Text)
    begin
        SAFTXMLHelper.AddNewXMLNode(AddressType, '');

        SAFTXMLHelper.AppendXMLNode('streetname', CopyStr(StreetName, 1, 100));

        if AddressType = 'postalAddress' then
            SAFTXMLHelper.AppendXMLNode('additionalAddressDetail', CopyStr(StreetName, 101, 100))
        else
            SAFTXMLHelper.AppendXMLNode('additionalAddressDetails', CopyStr(StreetName, 101, 100));

        SAFTXMLHelper.AppendXMLNode('city', City);
        SAFTXMLHelper.AppendXMLNode('postalCode', PostalCode);
        SAFTXMLHelper.AppendXMLNode('region', County);
        SAFTXMLHelper.AppendXMLNode('country', Country);

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportBusinessPartners()
    var
        Customer: Record Customer;
        Vendor: Record Vendor;
        ExportingBusPartnersTxt: Label 'Exporting Customers and Vendors to customerSuppliers XML element...';
    begin
        Customer.SetRange(Blocked, Customer.Blocked::" ");
        Vendor.SetRange(Blocked, Customer.Blocked::" ");
        if Customer.IsEmpty() and Vendor.IsEmpty() then
            exit;

        SAFTXMLHelper.AddNewXMLNode('customersSuppliers', '');
        if GuiAllowed() then begin
            Window.Update(1, ExportingBusPartnersTxt);
            TotalRecNo := Customer.Count() + Vendor.Count;
        end;

        if Customer.FindSet() then
            repeat
                CheckGuiAllowedAndUpdateWindow();
                ExportCustomer(Customer);
            until Customer.Next() = 0;

        if Vendor.FindSet() then
            repeat
                CheckGuiAllowedAndUpdateWindow();
                ExportVendor(Vendor);
            until Vendor.Next() = 0;

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportCustomer(Customer: Record Customer)
    begin
        SAFTXMLHelper.AddNewXMLNode('customerSupplier', '');

        if Customer."VAT Registration No." = '' then
            SAFTXMLHelper.AppendXMLNode('custSupID', ' ')
        else
            SAFTXMLHelper.AppendXMLNode('custSupID', Customer."VAT Registration No.");

        SAFTXMLHelper.AppendXMLNode('custSupName', CombineWithSpace(Customer.Name, Customer."Name 2", 100));
        SAFTXMLHelper.AppendXMLNode('custSupType', 'Customer');
        SAFTXMLHelper.AppendXMLNode('contact', CopyStr(Customer.Contact, 1, 50));
        SAFTXMLHelper.AppendXMLNode('telephone', Customer."Phone No.");
        SAFTXMLHelper.AppendXMLNode('fax', Customer."Fax No.");
        SAFTXMLHelper.AppendXMLNode('eMail', Customer."E-Mail");
        SAFTXMLHelper.AppendXMLNode('website', Customer."Home Page");
        SAFTXMLHelper.AppendXMLNode('taxRegistrationCountry', GetCountryISOCode(Customer."Country/Region Code"));
        SAFTXMLHelper.AppendXMLNode('taxRegIdent', FormatVATRegNo(Customer."VAT Registration No."));

        ExportAddress(
            'streetAddress', CombineWithSpace(Customer.Address, Customer."Address 2", 0),
            Customer.City, Customer."Post Code", Customer.County, GetCountryISOCode(Customer."Country/Region Code"));
        ExportAddress(
            'postalAddress', CombineWithSpace(Customer.Address, Customer."Address 2", 0),
            Customer.City, Customer."Post Code", Customer.County, GetCountryISOCode(Customer."Country/Region Code"));

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportVendor(Vendor: Record Vendor)
    begin
        SAFTXMLHelper.AddNewXMLNode('customerSupplier', '');

        if Vendor."VAT Registration No." = '' then
            SAFTXMLHelper.AppendXMLNode('custSupID', ' ')
        else
            SAFTXMLHelper.AppendXMLNode('custSupID', Vendor."VAT Registration No.");

        SAFTXMLHelper.AppendXMLNode('custSupName', CombineWithSpace(Vendor.Name, Vendor."Name 2", 100));
        SAFTXMLHelper.AppendXMLNode('custSupType', 'Supplier');
        SAFTXMLHelper.AppendXMLNode('contact', CopyStr(Vendor.Contact, 1, 50));
        SAFTXMLHelper.AppendXMLNode('telephone', Vendor."Phone No.");
        SAFTXMLHelper.AppendXMLNode('fax', Vendor."Fax No.");
        SAFTXMLHelper.AppendXMLNode('eMail', Vendor."E-Mail");
        SAFTXMLHelper.AppendXMLNode('website', Vendor."Home Page");
        SAFTXMLHelper.AppendXMLNode('taxRegistrationCountry', GetCountryISOCode(Vendor."Country/Region Code"));
        SAFTXMLHelper.AppendXMLNode('taxRegIdent', FormatVATRegNo(Vendor."VAT Registration No."));

        ExportAddress(
            'streetAddress', CombineWithSpace(Vendor.Address, Vendor."Address 2", 0),
            Vendor.City, Vendor."Post Code", Vendor.County, GetCountryISOCode(Vendor."Country/Region Code"));
        ExportAddress(
            'postalAddress', CombineWithSpace(Vendor.Address, Vendor."Address 2", 0),
            Vendor.City, Vendor."Post Code", Vendor.County, GetCountryISOCode(Vendor."Country/Region Code"));

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportChartOfAccounts()
    var
        GLAccount: Record "G/L Account";
        ExportingChartOfAccountsTxt: Label 'Exporting Chart of Accounts to generalLedger XML element...';
    begin
        GLAccount.SetRange("Account Type", GLAccount."Account Type"::Posting);
        if not GLAccount.FindSet() then
            exit;

        SAFTXMLHelper.AddNewXMLNode('generalLedger', '');

        if GuiAllowed() then begin
            Window.Update(1, ExportingChartOfAccountsTxt);
            TotalRecNo := GLAccount.Count();
        end;

        repeat
            CheckGuiAllowedAndUpdateWindow();

            SAFTXMLHelper.AddNewXMLNode('ledgerAccount', '');
            SAFTXMLHelper.AppendXMLNode('accID', GLAccount."No.");
            SAFTXMLHelper.AppendXMLNode('accDesc', GLAccount.Name);

            SAFTXMLHelper.FinalizeXMLNode();
        until GLAccount.Next() = 0;

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure AddVATCodeDetailsNode()
    begin
        SAFTXMLHelper.AddNewXMLNode('vatCodeDetails', '');
        _VATCodeDetailsXMLNode := SAFTXMLHelper.GetCurrXMLNode();
        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure RegisterVATCode(var POSEntrySalesLine: Record "NPR POS Entry Sales Line"; FirstUsedOn: Date)
    var
        VATPostingSetup: Record "VAT Posting Setup";
        VATCode: Code[20];
    begin
        VATCode := POSEntrySalesLine."VAT Identifier";
        if VATCode = '' then
            exit;
        if _VATCodeDates.ContainsKey(VATCode) then begin
            if FirstUsedOn < _VATCodeDates.Get(VATCode) then
                _VATCodeDates.Set(VATCode, FirstUsedOn);
            exit;
        end;

        _VATCodeDates.Add(VATCode, FirstUsedOn);
        // SKAT's code list defines only standard VAT code 1 (25 %) and 0 (0 %).
        if POSEntrySalesLine."VAT %" = 0 then
            _VATCodeStandardCodes.Add(VATCode, '0')
        else
            _VATCodeStandardCodes.Add(VATCode, '1');
        VATPostingSetup.SetLoadFields(Description);
        if VATPostingSetup.Get(POSEntrySalesLine."VAT Bus. Posting Group", POSEntrySalesLine."VAT Prod. Posting Group") and (VATPostingSetup.Description <> '') then
            _VATCodeDescs.Add(VATCode, VATPostingSetup.Description)
        else
            _VATCodeDescs.Add(VATCode, VATCode);
    end;

    local procedure ExportRegisteredVATCodes()
    var
        VATCode: Code[20];
    begin
        SAFTXMLHelper.ReopenXMLNode(_VATCodeDetailsXMLNode);
        foreach VATCode in _VATCodeDates.Keys() do begin
            SAFTXMLHelper.AddNewXMLNode('vatCodeDetail', '');

            SAFTXMLHelper.AppendXMLNode('vatCode', VATCode);
            SAFTXMLHelper.AppendXMLNode('dateOfEntry', FormatDate(_VATCodeDates.Get(VATCode)));
            SAFTXMLHelper.AppendXMLNode('vatDesc', _VATCodeDescs.Get(VATCode));
            SAFTXMLHelper.AppendXMLNode('standardVatCode', _VATCodeStandardCodes.Get(VATCode));

            SAFTXMLHelper.FinalizeXMLNode();
        end;
        SAFTXMLHelper.FinalizeXMLNode();

        if not _VATCodeDetailsXMLNode.HasElements() then
            _VATCodeDetailsXMLNode.Remove();
    end;

    local procedure ExportPeriods(SAFTExportLine: Record "NPR DK SAF-T Cash Export Line")
    var
        PeriodStartDate: Date;
        PeriodEndDate: Date;
        PeriodNo: Integer;
    begin
        SAFTXMLHelper.AddNewXMLNode('periods', '');

        PeriodStartDate := SAFTExportLine."Starting Date";
        while PeriodStartDate <= SAFTExportLine."Ending Date" do begin
            PeriodNo += 1;
            PeriodEndDate := CalcDate('<CM>', PeriodStartDate);
            if PeriodEndDate > SAFTExportLine."Ending Date" then
                PeriodEndDate := SAFTExportLine."Ending Date";

            SAFTXMLHelper.AddNewXMLNode('period', '');

            SAFTXMLHelper.AppendXMLNode('periodNumber', Format(PeriodNo));
            SAFTXMLHelper.AppendXMLNode('periodDesc', Format(PeriodStartDate, 0, '<Month Text> <Year4>'));
            SAFTXMLHelper.AppendXMLNode('startDatePeriod', FormatDate(PeriodStartDate));
            SAFTXMLHelper.AppendXMLNode('startTimePeriod', '00:00:00');
            SAFTXMLHelper.AppendXMLNode('endDatePeriod', FormatDate(PeriodEndDate));
            SAFTXMLHelper.AppendXMLNode('endTimePeriod', '23:59:59');

            SAFTXMLHelper.FinalizeXMLNode();

            PeriodStartDate := PeriodEndDate + 1;
        end;

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportSalespersons()
    var
        Employee: Record Employee;
        Salesperson: Record "Salesperson/Purchaser";
        ExportingSalespeopleTxt: Label 'Exporting Salesperson/Purchaser to employees XML element...';
        FirstName: Text;
        SurName: Text;
    begin
        SAFTXMLHelper.AddNewXMLNode('employees', '');
        _EmployeesXMLNode := SAFTXMLHelper.GetCurrXMLNode();
        Salesperson.SetLoadFields(Code, Name);
        if not Salesperson.FindSet() then begin
            SAFTXMLHelper.FinalizeXMLNode();
            exit;
        end;

        if GuiAllowed() then begin
            Window.Update(1, ExportingSalespeopleTxt);
            TotalRecNo := Salesperson.Count();
        end;

        Employee.SetLoadFields("No.", "First Name", "Last Name", "Employment Date");
        repeat
            CheckGuiAllowedAndUpdateWindow();

            Employee.SetRange("Salespers./Purch. Code", Salesperson.Code);
            if not Employee.FindFirst() then
                Employee.Init();

            FirstName := Employee."First Name";
            if FirstName = '' then
                FirstName := Salesperson.Name;
            if FirstName = '' then
                FirstName := Salesperson.Code;
            SurName := Employee."Last Name";
            if SurName = '' then
                SurName := Salesperson.Name;
            if SurName = '' then
                SurName := FirstName;

            SAFTXMLHelper.AddNewXMLNode('employee', '');

            SAFTXMLHelper.AppendXMLNode('empID', Salesperson.Code);
#if BC17 or BC18 or BC19
            SAFTXMLHelper.AppendXMLNode('dateOfEntry', FormatDate(Employee."Employment Date"));
#else
            if Employee."No." <> '' then
                SAFTXMLHelper.AppendXMLNode('dateOfEntry', FormatDate(DT2Date(Employee.SystemCreatedAt)))
            else
                SAFTXMLHelper.AppendXMLNode('dateOfEntry', FormatDate(DT2Date(Salesperson.SystemCreatedAt)));
#endif
            SAFTXMLHelper.AppendXMLNode('timeOfEntry', '08:00:00');
            SAFTXMLHelper.AppendXMLNode('firstName', CopyStr(FirstName, 1, 50));
            SAFTXMLHelper.AppendXMLNode('surName', CopyStr(SurName, 1, 100));

            SAFTXMLHelper.FinalizeXMLNode();
        until Salesperson.Next() = 0;

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportItems()
    var
        Item: Record Item;
        ExportingItemsTxt: Label 'Exporting Items to articles XML element...';
    begin
        SAFTXMLHelper.AddNewXMLNode('articles', '');
        _ArticlesXMLNode := SAFTXMLHelper.GetCurrXMLNode();

        Item.SetLoadFields(Description, "Description 2");
        if Item.FindSet() then begin
            if GuiAllowed() then begin
                Window.Update(1, ExportingItemsTxt);
                TotalRecNo := Item.Count();
            end;

            repeat
                CheckGuiAllowedAndUpdateWindow();
                ExportArticle(Item."No.", DT2Date(Item.SystemCreatedAt), CombineWithSpace(Item.Description, Item."Description 2", 0));
            until Item.Next() = 0;
        end;

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportArticle(ArtID: Text; DateOfEntry: Date; ArtDesc: Text)
    begin
        SAFTXMLHelper.AddNewXMLNode('article', '');

        SAFTXMLHelper.AppendXMLNode('artID', ArtID);
        SAFTXMLHelper.AppendXMLNode('dateOfEntry', FormatDate(DateOfEntry));
        SAFTXMLHelper.AppendXMLNode('artDesc', ArtDesc);

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure AddBasicsNode()
    begin
        SAFTXMLHelper.AddNewXMLNode('basics', '');
        _BasicsXMLNode := SAFTXMLHelper.GetCurrXMLNode();
        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure GetArtID(var POSEntrySalesLine: Record "NPR POS Entry Sales Line"): Text
    var
        Prefix: Text;
    begin
        case POSEntrySalesLine.Type of
            POSEntrySalesLine.Type::Item:
                exit(POSEntrySalesLine."No.");
            POSEntrySalesLine.Type::"G/L Account":
                Prefix := 'GL';
            POSEntrySalesLine.Type::Customer:
                Prefix := 'CUST';
            POSEntrySalesLine.Type::Voucher:
                Prefix := 'VOUCHER';
            POSEntrySalesLine.Type::Payout:
                Prefix := 'PAYOUT';
            else
                Prefix := 'ROUNDING';
        end;

        if POSEntrySalesLine."No." = '' then
            exit(Prefix);
        exit(Prefix + '-' + POSEntrySalesLine."No.");
    end;

    local procedure RegisterArticle(ArtID: Text; var POSEntrySalesLine: Record "NPR POS Entry Sales Line"; FirstSoldOn: Date)
    var
        Item: Record Item;
    begin
        if ArtID = '' then
            exit;
        if _RegisteredArticles.ContainsKey(ArtID) then begin
            if FirstSoldOn < _RegisteredArticleDates.Get(ArtID) then
                _RegisteredArticleDates.Set(ArtID, FirstSoldOn);
            exit;
        end;
        if POSEntrySalesLine.Type = POSEntrySalesLine.Type::Item then begin
            if not _ExistingItems.ContainsKey(POSEntrySalesLine."No.") then begin
                Item.SetLoadFields("No.");
                _ExistingItems.Add(POSEntrySalesLine."No.", Item.Get(POSEntrySalesLine."No."));
            end;
            if _ExistingItems.Get(POSEntrySalesLine."No.") then
                exit;
        end;

        if POSEntrySalesLine.Description <> '' then
            _RegisteredArticles.Add(ArtID, POSEntrySalesLine.Description)
        else
            _RegisteredArticles.Add(ArtID, ArtID);
        _RegisteredArticleDates.Add(ArtID, FirstSoldOn);
    end;

    local procedure ExportRegisteredArticles()
    var
        ArtID: Text;
    begin
        SAFTXMLHelper.ReopenXMLNode(_ArticlesXMLNode);
        foreach ArtID in _RegisteredArticles.Keys() do
            ExportArticle(ArtID, _RegisteredArticleDates.Get(ArtID), _RegisteredArticles.Get(ArtID));
        SAFTXMLHelper.FinalizeXMLNode();

        if not _ArticlesXMLNode.HasElements() then
            _ArticlesXMLNode.Remove();
    end;

    local procedure RegisterBasic(BasicID: Text; BasicType: Text; PredefinedBasicID: Text; BasicDesc: Text)
    begin
        if _BasicIDs.Contains(BasicID) then
            exit;

        _BasicIDs.Add(BasicID);
        _BasicTypes.Add(BasicID, BasicType);
        _BasicPredefinedIDs.Add(BasicID, PredefinedBasicID);
        if BasicDesc <> '' then
            _BasicDescs.Add(BasicID, BasicDesc)
        else
            _BasicDescs.Add(BasicID, BasicID);
    end;

    local procedure ExportRegisteredBasics()
    var
        BasicID: Text;
    begin
        SAFTXMLHelper.ReopenXMLNode(_BasicsXMLNode);
        foreach BasicID in _BasicIDs do begin
            SAFTXMLHelper.AddNewXMLNode('basic', '');

            SAFTXMLHelper.AppendXMLNode('basicType', _BasicTypes.Get(BasicID));
            SAFTXMLHelper.AppendXMLNode('basicID', BasicID);
            SAFTXMLHelper.AppendXMLNode('predefinedBasicID', _BasicPredefinedIDs.Get(BasicID));
            SAFTXMLHelper.AppendXMLNode('basicDesc', _BasicDescs.Get(BasicID));

            SAFTXMLHelper.FinalizeXMLNode();
        end;
        SAFTXMLHelper.FinalizeXMLNode();

        if not _BasicsXMLNode.HasElements() then
            _BasicsXMLNode.Remove();
    end;

    local procedure ExportLocations(var POSStore: Record "NPR POS Store"; SAFTExportLine: Record "NPR DK SAF-T Cash Export Line"; IncludeTransactions: Boolean; IncludeEvents: Boolean)
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SigningPOSAuditLog: Record "NPR POS Audit Log";
        TempPOSUnit: Record "NPR POS Unit" temporary;
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
        InStream: InStream;
        ExportLocationsMsg: Label 'Generating POS Stores XML element with transactions and events...';
        ExportUnit: Boolean;
        ExportUnitsWithHistory: Boolean;
        IsSigned: Boolean;
        Signature: Text;
    begin
        if GuiAllowed() then
            Window.Update(1, ExportLocationsMsg);

        if not POSStore.FindSet() then
            exit;

        ExportUnitsWithHistory := not AnyRegisterHasContent(POSStore, SAFTExportLine, IncludeTransactions, IncludeEvents);
        repeat
            POSUnit.SetRange("POS Store Code", POSStore.Code);
            if not POSUnit.IsEmpty() then begin
                TempPOSUnit.DeleteAll();

                POSUnit.SetLoadFields("No.", Name);
                POSUnit.FindSet();
                repeat
                    if ExportUnitsWithHistory then
                        ExportUnit := HasRegisterHistory(POSStore.Code, POSUnit."No.", IncludeTransactions, IncludeEvents)
                    else
                        ExportUnit := HasRegisterContent(POSStore.Code, POSUnit."No.", SAFTExportLine, IncludeTransactions, IncludeEvents);
                    if ExportUnit then begin
                        TempPOSUnit := POSUnit;
                        TempPOSUnit.Insert();
                    end;
                until POSUnit.Next() = 0;

                if TempPOSUnit.FindSet() then begin
                    SAFTXMLHelper.AddNewXMLNode('location', '');

                    SAFTXMLHelper.AppendXMLNode('name', CombineWithSpace(POSStore.Name, POSStore."Name 2", 100));

                    ExportAddress(
                        'streetAddress', CombineWithSpace(POSStore.Address, POSStore."Address 2", 0),
                        POSStore.City, POSStore."Post Code", POSStore.County, GetCountryISOCode(POSStore."Country/Region Code"));

                    repeat
                        SAFTXMLHelper.AddNewXMLNode('cashregister', '');

                        SAFTXMLHelper.AppendXMLNode('registerID', TempPOSUnit."No.");
                        SAFTXMLHelper.AppendXMLNode('regDesc', TempPOSUnit.Name);
                        Clear(_TransactionTypes);

                        if IncludeEvents then begin
                            Clear(POSAuditLog);
                            SetRegisterEventFilters(POSAuditLog, TempPOSUnit."No.", SAFTExportLine);
                            POSAuditLog.SetLoadFields("Entry No.", "Action Type", "Acted on POS Entry No.", "Acted on POS Entry Fiscal No.", "Active Salesperson Code", "Log Timestamp");
                            if POSAuditLog.FindSet() then
                                repeat
                                    SAFTXMLHelper.AddNewXMLNode('event', '');

                                    SAFTXMLHelper.AppendXMLNode('eventID', Format(POSAuditLog."Entry No."));
                                    SAFTXMLHelper.AppendXMLNode('eventType', GetEventType(POSAuditLog));
                                    SAFTXMLHelper.AppendXMLNode('transID', GetEventTransID(POSAuditLog));
                                    SAFTXMLHelper.AppendXMLNode('empID', GetEmpID(POSAuditLog."Active Salesperson Code"));
                                    SAFTXMLHelper.AppendXMLNode('eventDate', FormatDate(DT2Date(POSAuditLog."Log Timestamp")));
                                    SAFTXMLHelper.AppendXMLNode('eventTime', Format(DT2Time(POSAuditLog."Log Timestamp"), 0, 9));

                                    SAFTXMLHelper.FinalizeXMLNode();
                                until POSAuditLog.Next() = 0;

                            ExportZReportEvents(TempPOSUnit."No.", SAFTExportLine);
                        end;

                        if IncludeTransactions then begin
                            Clear(POSEntry);
                            SetRegisterTransactionFilters(POSEntry, POSStore.Code, TempPOSUnit."No.", SAFTExportLine);
                            POSEntry.SetLoadFields("Entry No.", "Entry Type", "Fiscal No.", "Document No.", "POS Unit No.", "Amount Incl. Tax", "Amount Excl. Tax", "Salesperson Code", "Entry Date", "Starting Time");
                            SigningPOSAuditLog.SetLoadFields("Certificate Thumbprint");
                            if POSEntry.FindSet() then
                                repeat
                                    SAFTXMLHelper.AddNewXMLNode('cashtransaction', '');

                                    SAFTXMLHelper.AppendXMLNode('nr', Format(POSEntry."Entry No."));
                                    SAFTXMLHelper.AppendXMLNode('transID', POSEntry."Fiscal No.");
                                    SAFTXMLHelper.AppendXMLNode('transType', GetTransactionType(POSEntry));
                                    SAFTXMLHelper.AppendXMLNode('transAmntIn', FormatAmount(POSEntry."Amount Incl. Tax"));
                                    SAFTXMLHelper.AppendXMLNode('transAmntEx', FormatAmount(POSEntry."Amount Excl. Tax"));

                                    if POSEntry."Amount Incl. Tax" > 0 then
                                        SAFTXMLHelper.AppendXMLNode('amntTp', 'C')
                                    else
                                        SAFTXMLHelper.AppendXMLNode('amntTp', 'D');

                                    SAFTXMLHelper.AppendXMLNode('empID', GetEmpID(POSEntry."Salesperson Code"));
                                    SAFTXMLHelper.AppendXMLNode('transDate', DKAuditMgt.FormatTransactionDate(POSEntry."Entry Date"));
                                    SAFTXMLHelper.AppendXMLNode('transTime', DKAuditMgt.FormatTransactionTime(POSEntry."Starting Time"));

                                    ExportTransactionLines(POSEntry);
                                    ExportRounding(POSEntry);
                                    ExportPayments(POSEntry);

                                    SigningPOSAuditLog.SetRange("Acted on POS Entry No.", POSEntry."Entry No.");
                                    SigningPOSAuditLog.SetFilter("Action Type", '%1|%2', SigningPOSAuditLog."Action Type"::DIRECT_SALE_END, SigningPOSAuditLog."Action Type"::CREDIT_SALE_END);
                                    IsSigned := SigningPOSAuditLog.FindFirst();
                                    if IsSigned then begin
                                        Clear(InStream);
                                        Clear(Signature);
                                        SigningPOSAuditLog.CalcFields("Electronic Signature");
                                        if SigningPOSAuditLog."Electronic Signature".HasValue() then begin
                                            SigningPOSAuditLog."Electronic Signature".CreateInStream(InStream);
                                            while (not InStream.EOS) do
                                                InStream.Read(Signature);
                                        end;
                                        SAFTXMLHelper.AppendXMLNode('signature', Signature);
                                    end;

                                    SAFTXMLHelper.AppendXMLNode('keyVersion', '1');

                                    if IsSigned then
                                        SAFTXMLHelper.AppendXMLNode('certificateData', GetCertificateData(SigningPOSAuditLog."Certificate Thumbprint"));

                                    SAFTXMLHelper.AppendXMLNode('voidTransaction', 'false');
                                    SAFTXMLHelper.AppendXMLNode('trainingID', 'false');

                                    SAFTXMLHelper.FinalizeXMLNode();
                                until POSEntry.Next() = 0;
                        end;
                        SAFTXMLHelper.FinalizeXMLNode();

                    until TempPOSUnit.Next() = 0;

                    SAFTXMLHelper.FinalizeXMLNode();
                end;
            end;
        until POSStore.Next() = 0;
        Clear(_TransactionTypes);
    end;

    local procedure AnyRegisterHasContent(var POSStore: Record "NPR POS Store"; SAFTExportLine: Record "NPR DK SAF-T Cash Export Line"; IncludeTransactions: Boolean; IncludeEvents: Boolean): Boolean
    var
        POSUnit: Record "NPR POS Unit";
        StoreToCheck: Record "NPR POS Store";
    begin
        StoreToCheck.CopyFilters(POSStore);
        StoreToCheck.SetLoadFields(Code);
        if StoreToCheck.FindSet() then
            repeat
                POSUnit.SetRange("POS Store Code", StoreToCheck.Code);
                POSUnit.SetLoadFields("No.");
                if POSUnit.FindSet() then
                    repeat
                        if HasRegisterContent(StoreToCheck.Code, POSUnit."No.", SAFTExportLine, IncludeTransactions, IncludeEvents) then
                            exit(true);
                    until POSUnit.Next() = 0;
            until StoreToCheck.Next() = 0;
        exit(false);
    end;

    local procedure HasRegisterHistory(POSStoreCode: Code[10]; POSUnitNo: Code[10]; IncludeTransactions: Boolean; IncludeEvents: Boolean): Boolean
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
    begin
        if IncludeTransactions then begin
            POSEntry.SetCurrentKey("POS Store Code", "POS Unit No.");
            POSEntry.SetRange("POS Store Code", POSStoreCode);
            POSEntry.SetRange("POS Unit No.", POSUnitNo);
            if not POSEntry.IsEmpty() then
                exit(true);
        end;
        if not IncludeEvents then
            exit(false);
        POSAuditLog.SetRange("Acted on POS Unit No.", POSUnitNo);
        exit(not POSAuditLog.IsEmpty());
    end;

    internal procedure IsPayInOrPayOutEntry(POSEntry: Record "NPR POS Entry"): Boolean
    begin
        exit(HasOnlyPayInOrPayOutLines(POSEntry));
    end;

    local procedure HasRegisterContent(POSStoreCode: Code[10]; POSUnitNo: Code[10]; SAFTExportLine: Record "NPR DK SAF-T Cash Export Line"; IncludeTransactions: Boolean; IncludeEvents: Boolean): Boolean
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        ZReport: Record "NPR POS Workshift Checkpoint";
    begin
        if IncludeTransactions then begin
            SetRegisterTransactionFilters(POSEntry, POSStoreCode, POSUnitNo, SAFTExportLine);
            if not POSEntry.IsEmpty() then
                exit(true);
        end;
        if not IncludeEvents then
            exit(false);
        SetRegisterEventFilters(POSAuditLog, POSUnitNo, SAFTExportLine);
        if not POSAuditLog.IsEmpty() then
            exit(true);
        SetZReportsInPeriodFilters(ZReport, POSUnitNo, SAFTExportLine);
        exit(not ZReport.IsEmpty());
    end;

    local procedure SetRegisterTransactionFilters(var POSEntry: Record "NPR POS Entry"; POSStoreCode: Code[10]; POSUnitNo: Code[10]; SAFTExportLine: Record "NPR DK SAF-T Cash Export Line")
    begin
        POSEntry.SetCurrentKey("POS Store Code", "POS Unit No.");
        POSEntry.SetRange("POS Store Code", POSStoreCode);
        POSEntry.SetRange("POS Unit No.", POSUnitNo);
        POSEntry.SetRange("Entry Date", SAFTExportLine."Starting Date", SAFTExportLine."Ending Date");
        POSEntry.SetFilter("Entry Type", '%1|%2', POSEntry."Entry Type"::"Credit Sale", POSEntry."Entry Type"::"Direct Sale");
        POSEntry.SetFilter("Fiscal No.", '<>%1', '');
    end;

    local procedure SetRegisterEventFilters(var POSAuditLog: Record "NPR POS Audit Log"; POSUnitNo: Code[10]; SAFTExportLine: Record "NPR DK SAF-T Cash Export Line")
    begin
        POSAuditLog.SetFilter("Log Timestamp", '%1..%2', CreateDateTime(SAFTExportLine."Starting Date", 0T), CreateDateTime(SAFTExportLine."Ending Date", 235959T));
        POSAuditLog.SetFilter("Action Type", '<>%1&<>%2', POSAuditLog."Action Type"::WORKSHIFT_END, POSAuditLog."Action Type"::GRANDTOTAL);
        POSAuditLog.SetRange("Acted on POS Unit No.", POSUnitNo);
    end;

    local procedure SetZReportsInPeriodFilters(var ZReport: Record "NPR POS Workshift Checkpoint"; POSUnitNo: Code[10]; SAFTExportLine: Record "NPR DK SAF-T Cash Export Line")
    begin
        SetClosedZReportFilters(ZReport, POSUnitNo);
        ZReport.SetFilter("Created At", '%1..%2', CreateDateTime(SAFTExportLine."Starting Date", 0T), CreateDateTime(SAFTExportLine."Ending Date", 235959T));
    end;

    internal procedure SetClosedZReportFilters(var ZReport: Record "NPR POS Workshift Checkpoint"; POSUnitNo: Code[10])
    begin
        ZReport.SetCurrentKey("POS Unit No.", Open, Type);
        ZReport.SetRange("POS Unit No.", POSUnitNo);
        ZReport.SetRange(Open, false);
        ZReport.SetRange(Type, ZReport.Type::ZREPORT);
        ZReport.SetFilter("POS Entry No.", '<>%1', 0);
    end;

    local procedure GetEventType(POSAuditLog: Record "NPR POS Audit Log"): Text
    var
        BasicID: Text;
        EventIDPrefixTok: Label 'EVENT-', Locked = true;
        ReturnReceiptIDTok: Label 'EVENT-RETURN_RECEIPT', Locked = true;
        ReturnReceiptTxt: Label 'Return receipt', Locked = true;
    begin
        if POSAuditLog."Action Type" = POSAuditLog."Action Type"::DIRECT_SALE_END then
            if IsReturnReceipt(POSAuditLog."Acted on POS Entry No.") then begin
                RegisterBasic(ReturnReceiptIDTok, '13', '13013', ReturnReceiptTxt);
                exit(ReturnReceiptIDTok);
            end;

        BasicID := EventIDPrefixTok + GetActionTypeName(POSAuditLog);
        RegisterBasic(BasicID, '13', GetPredefinedEventID(POSAuditLog), Format(POSAuditLog."Action Type"));
        exit(BasicID);
    end;

    local procedure IsReturnReceipt(POSEntryNo: Integer): Boolean
    var
        POSEntry: Record "NPR POS Entry";
    begin
        if not _TransactionTypes.ContainsKey(POSEntryNo) then begin
            POSEntry.SetLoadFields("Entry No.", "Entry Type", "Amount Incl. Tax");
            if not POSEntry.Get(POSEntryNo) then
                exit(false);
        end;
        POSEntry."Entry No." := POSEntryNo;
        exit(ClassifyTransaction(POSEntry) = _ReturnPaymentIDTok);
    end;

    local procedure GetActionTypeName(POSAuditLog: Record "NPR POS Audit Log"): Text
    var
        RecRef: RecordRef;
    begin
        if _ActionTypeNames = '' then begin
            RecRef.GetTable(POSAuditLog);
            _ActionTypeNames := RecRef.Field(POSAuditLog.FieldNo("Action Type")).OptionMembers();
        end;
        exit(SelectStr(POSAuditLog."Action Type" + 1, _ActionTypeNames));
    end;

    local procedure GetPredefinedEventID(POSAuditLog: Record "NPR POS Audit Log"): Text
    begin
        case POSAuditLog."Action Type" of
            POSAuditLog."Action Type"::SIGN_IN:
                exit('13003');
            POSAuditLog."Action Type"::SIGN_OUT:
                exit('13004');
            POSAuditLog."Action Type"::MANUAL_DRAWER_OPEN,
            POSAuditLog."Action Type"::AUTO_DRAWER_OPEN:
                exit('13005');
            POSAuditLog."Action Type"::DIRECT_SALE_END,
            POSAuditLog."Action Type"::CREDIT_SALE_END:
                exit('13012');
            POSAuditLog."Action Type"::RECEIPT_COPY:
                exit('13014');
            POSAuditLog."Action Type"::DATA_EXPORT:
                exit('13020');
            POSAuditLog."Action Type"::PRICE_CHANGE,
            POSAuditLog."Action Type"::MANUAL_PRICE_CHANGE:
                exit('13021');
            POSAuditLog."Action Type"::PRICE_CHECK:
                exit('13022');
            POSAuditLog."Action Type"::CANCEL_SALE_END:
                exit('13028');
        end;
        exit('13999');
    end;

    local procedure GetEventTransID(POSAuditLog: Record "NPR POS Audit Log"): Text
    var
        CancelledPOSEntry: Record "NPR POS Entry";
    begin
        if POSAuditLog."Acted on POS Entry Fiscal No." <> '' then
            exit(POSAuditLog."Acted on POS Entry Fiscal No.");

        if POSAuditLog."Action Type" = POSAuditLog."Action Type"::CANCEL_SALE_END then begin
            CancelledPOSEntry.SetLoadFields("Document No.");
            if CancelledPOSEntry.Get(POSAuditLog."Acted on POS Entry No.") then
                exit(CancelledPOSEntry."Document No.");
        end;
        exit('');
    end;

    local procedure GetEmpID(SalespersonCode: Code[20]): Text
    begin
        if SalespersonCode <> '' then
            exit(SalespersonCode);
        _SystemEmployeeUsed := true;
        exit(_SystemEmployeeIDTok);
    end;

    local procedure ExportSystemEmployee(SAFTExportLine: Record "NPR DK SAF-T Cash Export Line")
    var
        Salesperson: Record "Salesperson/Purchaser";
        SystemEmployeeNameTxt: Label 'System', Locked = true;
    begin
        SAFTXMLHelper.ReopenXMLNode(_EmployeesXMLNode);
        if _SystemEmployeeUsed and not Salesperson.Get(_SystemEmployeeIDTok) then begin
            SAFTXMLHelper.AddNewXMLNode('employee', '');
            SAFTXMLHelper.AppendXMLNode('empID', _SystemEmployeeIDTok);
            SAFTXMLHelper.AppendXMLNode('dateOfEntry', FormatDate(SAFTExportLine."Starting Date"));
            SAFTXMLHelper.AppendXMLNode('timeOfEntry', '00:00:00');
            SAFTXMLHelper.AppendXMLNode('firstName', SystemEmployeeNameTxt);
            SAFTXMLHelper.AppendXMLNode('surName', SystemEmployeeNameTxt);
            SAFTXMLHelper.FinalizeXMLNode();
        end;
        SAFTXMLHelper.FinalizeXMLNode();

        if not _EmployeesXMLNode.HasElements() then
            _EmployeesXMLNode.Remove();
    end;

    local procedure ExportZReportEvents(POSUnitNo: Code[10]; SAFTExportLine: Record "NPR DK SAF-T Cash Export Line")
    var
        PreviousZReport: Record "NPR POS Workshift Checkpoint";
        ZReport: Record "NPR POS Workshift Checkpoint";
        CashSales: Decimal;
        GrandTotalReturns: Decimal;
        GrandTotalSales: Decimal;
        Returns: Decimal;
        ReportNo: Integer;
    begin
        SetZReportsInPeriodFilters(ZReport, POSUnitNo, SAFTExportLine);
        ZReport.SetLoadFields("Entry No.", "POS Unit No.", "POS Entry No.", "Created At", "Salesperson Code");
        if not ZReport.FindSet() then
            exit;

        SetClosedZReportFilters(PreviousZReport, POSUnitNo);
        PreviousZReport.SetFilter("Entry No.", '<%1', ZReport."Entry No.");
        PreviousZReport.SetLoadFields("Entry No.", "POS Unit No.", "POS Entry No.", "Created At");
        ReportNo := PreviousZReport.Count();
        if not PreviousZReport.FindLast() then
            Clear(PreviousZReport);

        if PreviousZReport."POS Entry No." <> 0 then
            CalcCashSales(POSUnitNo, 0, PreviousZReport."POS Entry No." + 1, GrandTotalSales, GrandTotalReturns);

        repeat
            ReportNo += 1;
            CalcCashSales(POSUnitNo, PreviousZReport."POS Entry No.", ZReport."POS Entry No.", CashSales, Returns);
            GrandTotalSales += CashSales;
            GrandTotalReturns += Returns;
            ExportZReportEvent(ZReport, PreviousZReport, ReportNo, CashSales, Returns, GrandTotalSales, GrandTotalReturns);
            PreviousZReport := ZReport;
        until ZReport.Next() = 0;
    end;

    local procedure ExportZReportEvent(ZReport: Record "NPR POS Workshift Checkpoint"; PreviousZReport: Record "NPR POS Workshift Checkpoint"; ReportNo: Integer; CashSales: Decimal; Returns: Decimal; GrandTotalSales: Decimal; GrandTotalReturns: Decimal)
    var
        ReportDate: Date;
        ReportTime: Time;
        ZReportIDTok: Label 'EVENT-ZREPORT', Locked = true;
        ZReportTxt: Label 'Z report', Locked = true;
    begin
        RegisterBasic(ZReportIDTok, '13', '13009', ZReportTxt);
        GetZReportDateTime(ZReport, ReportDate, ReportTime);

        SAFTXMLHelper.AddNewXMLNode('event', '');

        SAFTXMLHelper.AppendXMLNode('eventID', 'Z-' + Format(ZReport."Entry No."));
        SAFTXMLHelper.AppendXMLNode('eventType', ZReportIDTok);
        SAFTXMLHelper.AppendXMLNode('empID', GetEmpID(ZReport."Salesperson Code"));
        SAFTXMLHelper.AppendXMLNode('eventDate', FormatDate(ReportDate));
        SAFTXMLHelper.AppendXMLNode('eventTime', Format(ReportTime, 0, 9));
        ExportZReport(ZReport, PreviousZReport, ReportNo, ReportDate, ReportTime, CashSales, Returns, GrandTotalSales, GrandTotalReturns);

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    internal procedure GetZReportDateTime(ZReport: Record "NPR POS Workshift Checkpoint"; var ReportDate: Date; var ReportTime: Time)
    var
        BalancingPOSEntry: Record "NPR POS Entry";
    begin
        BalancingPOSEntry.SetLoadFields("Entry Date", "Starting Time");
        if (ZReport."POS Entry No." <> 0) and BalancingPOSEntry.Get(ZReport."POS Entry No.") then begin
            ReportDate := BalancingPOSEntry."Entry Date";
            ReportTime := BalancingPOSEntry."Starting Time";
            exit;
        end;
        ReportDate := DT2Date(ZReport."Created At");
        ReportTime := DT2Time(ZReport."Created At");
    end;

    local procedure ExportZReport(ZReport: Record "NPR POS Workshift Checkpoint"; PreviousZReport: Record "NPR POS Workshift Checkpoint"; ReportNo: Integer; ReportDate: Date; ReportTime: Time; CashSales: Decimal; Returns: Decimal; GrandTotalSales: Decimal; GrandTotalReturns: Decimal)
    var
        TempZReportTotals: Record "NPR POS Workshift Checkpoint" temporary;
        VoidAmount: Decimal;
        ZReportTxt: Label 'Z report', Locked = true;
    begin
        CalcZReportTotals(ZReport, PreviousZReport, TempZReportTotals, VoidAmount);

        SAFTXMLHelper.AddNewXMLNode('eventReport', '');

        SAFTXMLHelper.AppendXMLNode('reportID', Format(ReportNo));
        SAFTXMLHelper.AppendXMLNode('reportType', ZReportTxt);
        SAFTXMLHelper.AppendXMLNode('companyIdent', CompanyInformation."VAT Registration No.");
        SAFTXMLHelper.AppendXMLNode('companyName', CombineWithSpace(CompanyInformation.Name, CompanyInformation."Name 2", 100));
        SAFTXMLHelper.AppendXMLNode('reportDate', FormatDate(ReportDate));
        SAFTXMLHelper.AppendXMLNode('reportTime', Format(ReportTime, 0, 9));
        SAFTXMLHelper.AppendXMLNode('registerID', ZReport."POS Unit No.");

        SAFTXMLHelper.AddNewXMLNode('reportTotalCashSales', '');
        SAFTXMLHelper.AppendXMLNode('totalCashSaleAmnt', FormatAmount(CashSales));
        SAFTXMLHelper.FinalizeXMLNode();

        ExportZReportArtGroups(ZReport, PreviousZReport);
        ExportZReportPayments(ZReport, PreviousZReport);
        ExportZReportCashSalesVAT(ZReport, PreviousZReport);

        SAFTXMLHelper.AppendXMLNode('reportOpeningChangeFloat', FormatAmount(GetOpeningFloat(ZReport)));
        SAFTXMLHelper.AppendXMLNode('reportReceiptNum', Format(TempZReportTotals."Receipts Count"));
        SAFTXMLHelper.AppendXMLNode('reportOpenCashBoxNum', Format(TempZReportTotals."Cash Drawer Open Count"));
        SAFTXMLHelper.AppendXMLNode('reportReceiptCopyNum', Format(TempZReportTotals."Receipt Copies Count"));
        SAFTXMLHelper.AppendXMLNode('reportReceiptCopyAmnt', FormatAmount(TempZReportTotals."Receipt Copies Sales (LCY)"));
        SAFTXMLHelper.AppendXMLNode('reportReceiptProformaNum', '0');
        SAFTXMLHelper.AppendXMLNode('reportReceiptProformaAmnt', '0');
        SAFTXMLHelper.AppendXMLNode('reportReturnNum', Format(TempZReportTotals."Direct Item Returns Line Count"));
        SAFTXMLHelper.AppendXMLNode('reportReturnAmnt', FormatAmount(Returns));
        SAFTXMLHelper.AppendXMLNode('reportDiscountNum', Format(TempZReportTotals."Discounts Count"));
        SAFTXMLHelper.AppendXMLNode('reportDiscountAmnt', FormatAmount(TempZReportTotals."Total Discount (LCY)"));
        SAFTXMLHelper.AppendXMLNode('reportVoidTransNum', Format(TempZReportTotals."Cancelled Sales Count"));
        SAFTXMLHelper.AppendXMLNode('reportVoidTransAmnt', FormatAmount(VoidAmount));

        ExportZReportCorrLines(ZReport, PreviousZReport);
        ExportZReportPriceInquiries(ZReport, PreviousZReport);

        SAFTXMLHelper.AddNewXMLNode('reportOtherCorrs', '');
        SAFTXMLHelper.AddNewXMLNode('reportOtherCorr', '');
        SAFTXMLHelper.AppendXMLNode('otherCorrType', 'NONE');
        SAFTXMLHelper.AppendXMLNode('otherCorrNum', '0');
        SAFTXMLHelper.AppendXMLNode('otherCorrAmnt', '0');
        SAFTXMLHelper.FinalizeXMLNode();
        SAFTXMLHelper.FinalizeXMLNode();

        SAFTXMLHelper.AppendXMLNode('reportReceiptDeliveryNum', '0');
        SAFTXMLHelper.AppendXMLNode('reportReceiptDeliveryAmnt', '0');
        SAFTXMLHelper.AppendXMLNode('reportTrainingNum', '0');
        SAFTXMLHelper.AppendXMLNode('reportTrainingAmnt', '0');

        SAFTXMLHelper.AppendXMLNode('reportGrandTotalSales', FormatAmount(GrandTotalSales));
        SAFTXMLHelper.AppendXMLNode('reportGrandTotalReturn', FormatAmount(GrandTotalReturns));
        SAFTXMLHelper.AppendXMLNode('reportGrandTotalSalesNet', FormatAmount(GrandTotalSales + GrandTotalReturns));

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure GetOpeningFloat(ZReport: Record "NPR POS Workshift Checkpoint") OpeningFloat: Decimal
    var
        PaymentBinCheckpoint: Record "NPR POS Payment Bin Checkp.";
        POSPaymentMethod: Record "NPR POS Payment Method";
    begin
        PaymentBinCheckpoint.SetCurrentKey("Workshift Checkpoint Entry No.");
        PaymentBinCheckpoint.SetRange("Workshift Checkpoint Entry No.", ZReport."Entry No.");
        PaymentBinCheckpoint.SetRange("Currency Code", '');
        PaymentBinCheckpoint.SetFilter("Float Amount", '<>%1', 0);
        PaymentBinCheckpoint.SetLoadFields("Payment Method No.", "Float Amount");
        POSPaymentMethod.SetLoadFields("Processing Type");
        if PaymentBinCheckpoint.FindSet() then
            repeat
                if POSPaymentMethod.Get(PaymentBinCheckpoint."Payment Method No.") then
                    if POSPaymentMethod."Processing Type" = POSPaymentMethod."Processing Type"::CASH then
                        OpeningFloat += PaymentBinCheckpoint."Float Amount";
            until PaymentBinCheckpoint.Next() = 0;
    end;

    local procedure SetCashSaleFilters(var POSEntry: Record "NPR POS Entry"; POSUnitNo: Code[10]; AfterEntryNo: Integer; BeforeEntryNo: Integer)
    begin
        POSEntry.SetRange("POS Unit No.", POSUnitNo);
        POSEntry.SetRange("Entry No.", AfterEntryNo + 1, BeforeEntryNo - 1);
        POSEntry.SetFilter("Entry Type", '%1|%2', POSEntry."Entry Type"::"Direct Sale", POSEntry."Entry Type"::"Credit Sale");
        POSEntry.SetFilter("Fiscal No.", '<>%1', '');
    end;

    local procedure CalcCashSales(POSUnitNo: Code[10]; AfterEntryNo: Integer; BeforeEntryNo: Integer; var CashSales: Decimal; var Returns: Decimal)
    var
        POSEntry: Record "NPR POS Entry";
        IsPayment: Boolean;
    begin
        SetCashSaleFilters(POSEntry, POSUnitNo, AfterEntryNo, BeforeEntryNo);
        POSEntry.CalcSums("Amount Incl. Tax", "Item Returns (LCY)");
        CashSales := POSEntry."Amount Incl. Tax";
        Returns := POSEntry."Item Returns (LCY)";

        POSEntry.SetRange("Entry Type", POSEntry."Entry Type"::"Direct Sale");
        POSEntry.SetRange("Item Sales (LCY)", 0);
        POSEntry.SetRange("Item Returns (LCY)", 0);
        POSEntry.SetFilter("Amount Incl. Tax", '<>%1', 0);
        POSEntry.SetLoadFields("Entry No.", "Entry Type", "Amount Incl. Tax");
        if POSEntry.FindSet() then
            repeat
                if _TransactionTypes.ContainsKey(POSEntry."Entry No.") then
                    IsPayment := IsPayInOrPayOut(POSEntry)
                else
                    IsPayment := HasOnlyPayInOrPayOutLines(POSEntry);
                if IsPayment then
                    CashSales -= POSEntry."Amount Incl. Tax";
            until POSEntry.Next() = 0;

        CashSales -= Returns;
    end;

    local procedure SetZReportSaleFilters(var POSEntry: Record "NPR POS Entry"; ZReport: Record "NPR POS Workshift Checkpoint"; PreviousZReport: Record "NPR POS Workshift Checkpoint")
    begin
        SetCashSaleFilters(POSEntry, ZReport."POS Unit No.", PreviousZReport."POS Entry No.", ZReport."POS Entry No.");
    end;

    local procedure SetZReportAuditLogFilters(var POSAuditLog: Record "NPR POS Audit Log"; ZReport: Record "NPR POS Workshift Checkpoint"; PreviousZReport: Record "NPR POS Workshift Checkpoint")
    begin
        POSAuditLog.SetCurrentKey("Acted on POS Unit No.", "Action Type");
        POSAuditLog.SetRange("Acted on POS Unit No.", ZReport."POS Unit No.");
        if PreviousZReport."Created At" = 0DT then
            POSAuditLog.SetFilter("Log Timestamp", '<=%1', ZReport."Created At")
        else
            POSAuditLog.SetFilter("Log Timestamp", '>%1&<=%2', PreviousZReport."Created At", ZReport."Created At");
    end;

    local procedure CalcZReportTotals(ZReport: Record "NPR POS Workshift Checkpoint"; PreviousZReport: Record "NPR POS Workshift Checkpoint"; var TempZReportTotals: Record "NPR POS Workshift Checkpoint" temporary; var VoidAmount: Decimal)
    var
        CancelPOSAuditLog: Record "NPR POS Audit Log";
        CopiedPOSEntry: Record "NPR POS Entry";
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        CancelledAmount: Decimal;
    begin
        TempZReportTotals.Init();
        VoidAmount := 0;

        SetZReportSaleFilters(POSEntry, ZReport, PreviousZReport);
        TempZReportTotals."Receipts Count" := POSEntry.Count();
        POSEntry.SetLoadFields("Entry No.");
        if POSEntry.FindSet() then
            repeat
                POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
                POSEntrySalesLine.SetRange("Exclude from Posting", false);
                POSEntrySalesLine.SetLoadFields(Type, Quantity, "Line Discount Amount Incl. VAT");
                if POSEntrySalesLine.FindSet() then
                    repeat
                        if POSEntrySalesLine."Line Discount Amount Incl. VAT" <> 0 then begin
                            TempZReportTotals."Discounts Count" += 1;
                            TempZReportTotals."Total Discount (LCY)" += Round(POSEntrySalesLine."Line Discount Amount Incl. VAT");
                        end;
                        if (POSEntrySalesLine.Type = POSEntrySalesLine.Type::Item) and (POSEntrySalesLine.Quantity < 0) then
                            TempZReportTotals."Direct Item Returns Line Count" += 1;
                    until POSEntrySalesLine.Next() = 0;
            until POSEntry.Next() = 0;

        POSEntry.SetRange("Fiscal No.");
        POSEntry.SetRange("Entry Type", POSEntry."Entry Type"::"Cancelled Sale");
        TempZReportTotals."Cancelled Sales Count" := POSEntry.Count();
        CancelPOSAuditLog.SetCurrentKey("Active POS Sale SystemId");
        CancelPOSAuditLog.SetRange("Action Type", CancelPOSAuditLog."Action Type"::CANCEL_POS_SALE_LINE);
        if POSEntry.FindSet() then
            repeat
                CancelPOSAuditLog.SetRange("Active POS Sale SystemId", POSEntry.SystemId);
                SumLoggedAmounts(CancelPOSAuditLog, CancelledAmount);
                VoidAmount += CancelledAmount;
            until POSEntry.Next() = 0;

        SetZReportAuditLogFilters(POSAuditLog, ZReport, PreviousZReport);
        POSAuditLog.SetFilter("Action Type", '%1|%2', POSAuditLog."Action Type"::MANUAL_DRAWER_OPEN, POSAuditLog."Action Type"::AUTO_DRAWER_OPEN);
        TempZReportTotals."Cash Drawer Open Count" := POSAuditLog.Count();

        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::RECEIPT_COPY);
        POSAuditLog.SetLoadFields("Acted on POS Entry No.");
        CopiedPOSEntry.SetLoadFields("Amount Incl. Tax");
        if POSAuditLog.FindSet() then
            repeat
                TempZReportTotals."Receipt Copies Count" += 1;
                if CopiedPOSEntry.Get(POSAuditLog."Acted on POS Entry No.") then
                    TempZReportTotals."Receipt Copies Sales (LCY)" += CopiedPOSEntry."Amount Incl. Tax";
            until POSAuditLog.Next() = 0;
    end;

    local procedure ExportZReportArtGroups(ZReport: Record "NPR POS Workshift Checkpoint"; PreviousZReport: Record "NPR POS Workshift Checkpoint")
    var
        POSEntry: Record "NPR POS Entry";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        ArtGroupAmounts: Dictionary of [Code[20], Decimal];
        ArtGroupNums: Dictionary of [Code[20], Decimal];
        ItemCategoryCode: Code[20];
    begin
        SetZReportSaleFilters(POSEntry, ZReport, PreviousZReport);
        POSEntry.SetLoadFields("Entry No.");
        if POSEntry.FindSet() then
            repeat
                POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
                POSEntrySalesLine.SetRange("Exclude from Posting", false);
                POSEntrySalesLine.SetRange(Type, POSEntrySalesLine.Type::Item);
                POSEntrySalesLine.SetFilter(Quantity, '>0');
                POSEntrySalesLine.SetLoadFields("Item Category Code", Quantity, "Amount Incl. VAT (LCY)");
                if POSEntrySalesLine.FindSet() then
                    repeat
                        ItemCategoryCode := POSEntrySalesLine."Item Category Code";
                        if not ArtGroupNums.ContainsKey(ItemCategoryCode) then begin
                            ArtGroupNums.Add(ItemCategoryCode, 0);
                            ArtGroupAmounts.Add(ItemCategoryCode, 0);
                        end;
                        ArtGroupNums.Set(ItemCategoryCode, ArtGroupNums.Get(ItemCategoryCode) + POSEntrySalesLine.Quantity);
                        ArtGroupAmounts.Set(ItemCategoryCode, ArtGroupAmounts.Get(ItemCategoryCode) + POSEntrySalesLine."Amount Incl. VAT (LCY)");
                    until POSEntrySalesLine.Next() = 0;
            until POSEntry.Next() = 0;

        SAFTXMLHelper.AddNewXMLNode('reportArtGroups', '');
        if ArtGroupNums.Count() = 0 then
            ExportZReportArtGroup('', 0, 0)
        else
            foreach ItemCategoryCode in ArtGroupNums.Keys() do
                ExportZReportArtGroup(ItemCategoryCode, ArtGroupNums.Get(ItemCategoryCode), ArtGroupAmounts.Get(ItemCategoryCode));
        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportZReportArtGroup(ItemCategoryCode: Code[20]; ArtGroupNum: Decimal; ArtGroupAmount: Decimal)
    begin
        SAFTXMLHelper.AddNewXMLNode('reportArtGroup', '');
        SAFTXMLHelper.AppendXMLNode('artGroupID', GetArtGroupID(ItemCategoryCode));
        SAFTXMLHelper.AppendXMLNode('artGroupNum', Format(ArtGroupNum, 0, 9));
        SAFTXMLHelper.AppendXMLNode('artGroupAmnt', FormatAmount(ArtGroupAmount));
        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure GetArtGroupID(ItemCategoryCode: Code[20]): Text
    var
        ItemCategory: Record "Item Category";
        BasicID: Text;
        ArtGroupIDPrefixTok: Label 'ARTGROUP-', Locked = true;
        NoArtGroupIDTok: Label 'ARTGROUP-NONE', Locked = true;
        NoArtGroupTxt: Label 'No article group', Locked = true;
    begin
        if ItemCategoryCode = '' then begin
            RegisterBasic(NoArtGroupIDTok, '04', '', NoArtGroupTxt);
            exit(NoArtGroupIDTok);
        end;

        BasicID := ArtGroupIDPrefixTok + ItemCategoryCode;
        if not _BasicIDs.Contains(BasicID) then begin
            ItemCategory.SetLoadFields(Description);
            if not ItemCategory.Get(ItemCategoryCode) then
                Clear(ItemCategory);
            RegisterBasic(BasicID, '04', '', ItemCategory.Description);
        end;
        exit(BasicID);
    end;

    local procedure ExportZReportPayments(ZReport: Record "NPR POS Workshift Checkpoint"; PreviousZReport: Record "NPR POS Workshift Checkpoint")
    var
        POSEntry: Record "NPR POS Entry";
        POSEntryPaymentLine: Record "NPR POS Entry Payment Line";
        EmpPaymentAmounts: Dictionary of [Text, Decimal];
        EmpPaymentEmpIDs: Dictionary of [Text, Code[20]];
        EmpPaymentNums: Dictionary of [Text, Integer];
        EmpPaymentTypes: Dictionary of [Text, Code[10]];
        PaymentAmounts: Dictionary of [Code[10], Decimal];
        PaymentNums: Dictionary of [Code[10], Integer];
        PaymentType: Code[10];
        EmpPaymentKey: Text;
    begin
        SetZReportSaleFilters(POSEntry, ZReport, PreviousZReport);
        POSEntry.SetLoadFields("Entry No.", "Salesperson Code");
        if POSEntry.FindSet() then
            repeat
                POSEntryPaymentLine.SetRange("POS Entry No.", POSEntry."Entry No.");
                POSEntryPaymentLine.SetLoadFields("POS Payment Method Code", "Amount (LCY)");
                if POSEntryPaymentLine.FindSet() then
                    repeat
                        PaymentType := POSEntryPaymentLine."POS Payment Method Code";
                        RegisterPaymentType(PaymentType);
                        if not PaymentNums.ContainsKey(PaymentType) then begin
                            PaymentNums.Add(PaymentType, 0);
                            PaymentAmounts.Add(PaymentType, 0);
                        end;
                        PaymentNums.Set(PaymentType, PaymentNums.Get(PaymentType) + 1);
                        PaymentAmounts.Set(PaymentType, PaymentAmounts.Get(PaymentType) + POSEntryPaymentLine."Amount (LCY)");

                        EmpPaymentKey := POSEntry."Salesperson Code" + '|' + PaymentType;
                        if not EmpPaymentNums.ContainsKey(EmpPaymentKey) then begin
                            EmpPaymentEmpIDs.Add(EmpPaymentKey, POSEntry."Salesperson Code");
                            EmpPaymentTypes.Add(EmpPaymentKey, PaymentType);
                            EmpPaymentNums.Add(EmpPaymentKey, 0);
                            EmpPaymentAmounts.Add(EmpPaymentKey, 0);
                        end;
                        EmpPaymentNums.Set(EmpPaymentKey, EmpPaymentNums.Get(EmpPaymentKey) + 1);
                        EmpPaymentAmounts.Set(EmpPaymentKey, EmpPaymentAmounts.Get(EmpPaymentKey) + POSEntryPaymentLine."Amount (LCY)");
                    until POSEntryPaymentLine.Next() = 0;
            until POSEntry.Next() = 0;

        SAFTXMLHelper.AddNewXMLNode('reportPayments', '');
        if PaymentNums.Count() = 0 then
            ExportZReportPayment('reportPayment', '', 'NONE', 0, 0)
        else
            foreach PaymentType in PaymentNums.Keys() do
                ExportZReportPayment('reportPayment', '', PaymentType, PaymentNums.Get(PaymentType), PaymentAmounts.Get(PaymentType));
        SAFTXMLHelper.FinalizeXMLNode();

        SAFTXMLHelper.AddNewXMLNode('reportEmpPayments', '');
        if EmpPaymentNums.Count() = 0 then
            ExportZReportPayment('reportEmpPayment', GetEmpID(ZReport."Salesperson Code"), 'NONE', 0, 0)
        else
            foreach EmpPaymentKey in EmpPaymentNums.Keys() do
                ExportZReportPayment(
                    'reportEmpPayment', GetEmpID(EmpPaymentEmpIDs.Get(EmpPaymentKey)), EmpPaymentTypes.Get(EmpPaymentKey),
                    EmpPaymentNums.Get(EmpPaymentKey), EmpPaymentAmounts.Get(EmpPaymentKey));
        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportZReportPayment(ElementName: Text; EmpID: Text; PaymentType: Text; PaymentNum: Integer; PaymentAmount: Decimal)
    begin
        SAFTXMLHelper.AddNewXMLNode(ElementName, '');
        SAFTXMLHelper.AppendXMLNode('empID', EmpID);
        SAFTXMLHelper.AppendXMLNode('paymentType', PaymentType);
        SAFTXMLHelper.AppendXMLNode('paymentNum', Format(PaymentNum));
        SAFTXMLHelper.AppendXMLNode('paymentAmnt', FormatAmount(PaymentAmount));
        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportZReportCashSalesVAT(ZReport: Record "NPR POS Workshift Checkpoint"; PreviousZReport: Record "NPR POS Workshift Checkpoint")
    var
        POSEntry: Record "NPR POS Entry";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        CashSaleAmounts: Dictionary of [Text, Decimal];
        VATAmounts: Dictionary of [Text, Decimal];
        VATCodes: Dictionary of [Text, Code[20]];
        VATPercs: Dictionary of [Text, Decimal];
        VATKey: Text;
    begin
        SetZReportSaleFilters(POSEntry, ZReport, PreviousZReport);
        POSEntry.SetLoadFields("Entry No.", "Entry Date", "Entry Type", "Amount Incl. Tax");
        if POSEntry.FindSet() then
            repeat
                POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
                POSEntrySalesLine.SetRange("Exclude from Posting", false);
                POSEntrySalesLine.SetFilter(Type, '<>%1&<>%2', POSEntrySalesLine.Type::Comment, POSEntrySalesLine.Type::Rounding);
                POSEntrySalesLine.SetLoadFields("VAT %", "VAT Identifier", "VAT Bus. Posting Group", "VAT Prod. Posting Group", "Amount Incl. VAT (LCY)", "Amount Excl. VAT (LCY)");
                if not IsPayInOrPayOut(POSEntry) and POSEntrySalesLine.FindSet() then
                    repeat
                        VATKey := POSEntrySalesLine."VAT Identifier" + '|' + Format(POSEntrySalesLine."VAT %", 0, 9);
                        if not VATCodes.ContainsKey(VATKey) then begin
                            VATCodes.Add(VATKey, POSEntrySalesLine."VAT Identifier");
                            VATPercs.Add(VATKey, POSEntrySalesLine."VAT %");
                            CashSaleAmounts.Add(VATKey, 0);
                            VATAmounts.Add(VATKey, 0);
                        end;
                        CashSaleAmounts.Set(VATKey, CashSaleAmounts.Get(VATKey) + POSEntrySalesLine."Amount Excl. VAT (LCY)");
                        VATAmounts.Set(VATKey, VATAmounts.Get(VATKey) + POSEntrySalesLine."Amount Incl. VAT (LCY)" - POSEntrySalesLine."Amount Excl. VAT (LCY)");
                        RegisterVATCode(POSEntrySalesLine, POSEntry."Entry Date");
                    until POSEntrySalesLine.Next() = 0;
            until POSEntry.Next() = 0;

        SAFTXMLHelper.AddNewXMLNode('reportCashSalesVat', '');
        if VATCodes.Count() = 0 then
            ExportZReportCashSaleVAT('', 0, 0, 0)
        else
            foreach VATKey in VATCodes.Keys() do
                ExportZReportCashSaleVAT(VATCodes.Get(VATKey), VATPercs.Get(VATKey), CashSaleAmounts.Get(VATKey), VATAmounts.Get(VATKey));
        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportZReportCashSaleVAT(VATCode: Code[20]; VATPerc: Decimal; CashSaleAmount: Decimal; VATAmount: Decimal)
    begin
        SAFTXMLHelper.AddNewXMLNode('reportCashSaleVat', '');
        SAFTXMLHelper.AppendXMLNode('vatCode', VATCode);
        SAFTXMLHelper.AppendXMLNode('vatPerc', Format(VATPerc, 0, 9));
        SAFTXMLHelper.AppendXMLNode('cashSaleAmnt', FormatAmount(CashSaleAmount));
        SAFTXMLHelper.AppendXMLNode('vatAmnt', FormatAmount(VATAmount));
        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportZReportCorrLines(ZReport: Record "NPR POS Workshift Checkpoint"; PreviousZReport: Record "NPR POS Workshift Checkpoint")
    var
        POSAuditLog: Record "NPR POS Audit Log";
        DeletedLineTxt: Label 'Deleted line', Locked = true;
    begin
        SAFTXMLHelper.AddNewXMLNode('reportCorrLines', '');

        SetZReportAuditLogFilters(POSAuditLog, ZReport, PreviousZReport);
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DELETE_POS_SALE_LINE);
        if not ExportZReportCorrLine(POSAuditLog, DeletedLineTxt) then begin
            SAFTXMLHelper.AddNewXMLNode('reportCorrLine', '');
            SAFTXMLHelper.AppendXMLNode('corrLineType', 'NONE');
            SAFTXMLHelper.AppendXMLNode('corrLineNum', '0');
            SAFTXMLHelper.AppendXMLNode('corrLineAmnt', '0');
            SAFTXMLHelper.FinalizeXMLNode();
        end;

        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportZReportCorrLine(var POSAuditLog: Record "NPR POS Audit Log"; CorrLineType: Text): Boolean
    var
        CorrLineAmount: Decimal;
        CorrLineNum: Integer;
    begin
        CorrLineNum := SumLoggedAmounts(POSAuditLog, CorrLineAmount);
        if CorrLineNum = 0 then
            exit(false);

        SAFTXMLHelper.AddNewXMLNode('reportCorrLine', '');
        SAFTXMLHelper.AppendXMLNode('corrLineType', CorrLineType);
        SAFTXMLHelper.AppendXMLNode('corrLineNum', Format(CorrLineNum));
        SAFTXMLHelper.AppendXMLNode('corrLineAmnt', FormatAmount(CorrLineAmount));
        SAFTXMLHelper.FinalizeXMLNode();
        exit(true);
    end;

    local procedure SumLoggedAmounts(var POSAuditLog: Record "NPR POS Audit Log"; var TotalAmount: Decimal) EntryCount: Integer
    var
        LoggedAmount: Decimal;
    begin
        TotalAmount := 0;
        POSAuditLog.SetLoadFields("Additional Information");
        if POSAuditLog.FindSet() then
            repeat
                EntryCount += 1;
                if Evaluate(LoggedAmount, POSAuditLog."Additional Information", 9) then
                    TotalAmount += LoggedAmount;
            until POSAuditLog.Next() = 0;
    end;

    local procedure ExportZReportPriceInquiries(ZReport: Record "NPR POS Workshift Checkpoint"; PreviousZReport: Record "NPR POS Workshift Checkpoint")
    var
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        SetZReportAuditLogFilters(POSAuditLog, ZReport, PreviousZReport);
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::PRICE_CHECK);

        SAFTXMLHelper.AddNewXMLNode('reportPriceInquiries', '');
        SAFTXMLHelper.AddNewXMLNode('reportPriceInquiry', '');
        SAFTXMLHelper.AppendXMLNode('priceInquiryGroup', GetArtGroupID(''));
        SAFTXMLHelper.AppendXMLNode('priceInquiryNum', Format(POSAuditLog.Count()));
        SAFTXMLHelper.AppendXMLNode('priceInquiryAmnt', '0');
        SAFTXMLHelper.FinalizeXMLNode();
        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure GetTransactionType(var POSEntry: Record "NPR POS Entry"): Text
    var
        TransactionTypeID: Text;
    begin
        TransactionTypeID := ClassifyTransaction(POSEntry);
        case TransactionTypeID of
            _CreditSaleAndReturnIDTok:
                RegisterBasic(TransactionTypeID, '11', '11017', _CreditSaleAndReturnTxt);
            _CreditSaleIDTok:
                RegisterBasic(TransactionTypeID, '11', '11002', _CreditSaleTxt);
            _ReceivingPaymentIDTok:
                RegisterBasic(TransactionTypeID, '11', '11005', _ReceivingPaymentTxt);
            _OutPaymentIDTok:
                RegisterBasic(TransactionTypeID, '11', '11010', _OutPaymentTxt);
            _InPaymentIDTok:
                RegisterBasic(TransactionTypeID, '11', '11011', _InPaymentTxt);
            _CashSaleAndReturnIDTok:
                RegisterBasic(TransactionTypeID, '11', '11016', _CashSaleAndReturnTxt);
            _ReturnPaymentIDTok:
                RegisterBasic(TransactionTypeID, '11', '11006', _ReturnPaymentTxt);
            else
                RegisterBasic(TransactionTypeID, '11', '11001', _CashSaleTxt);
        end;
        exit(TransactionTypeID);
    end;

    local procedure ClassifyTransaction(var POSEntry: Record "NPR POS Entry") TransactionTypeID: Text
    var
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        HasReturns: Boolean;
        HasSales: Boolean;
    begin
        if _TransactionTypes.Get(POSEntry."Entry No.", TransactionTypeID) then
            exit(TransactionTypeID);

        POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntrySalesLine.SetRange("Exclude from Posting", false);
        POSEntrySalesLine.SetRange(Type, POSEntrySalesLine.Type::Item);
        POSEntrySalesLine.SetFilter(Quantity, '>0');
        HasSales := not POSEntrySalesLine.IsEmpty();
        POSEntrySalesLine.SetFilter(Quantity, '<0');
        HasReturns := not POSEntrySalesLine.IsEmpty();

        if POSEntry."Entry Type" = POSEntry."Entry Type"::"Credit Sale" then begin
            if HasSales and HasReturns then
                TransactionTypeID := _CreditSaleAndReturnIDTok
            else
                TransactionTypeID := _CreditSaleIDTok;
            _TransactionTypes.Add(POSEntry."Entry No.", TransactionTypeID);
            exit(TransactionTypeID);
        end;

        if not (HasSales or HasReturns) then begin
            POSEntrySalesLine.SetRange(Quantity);
            POSEntrySalesLine.SetRange(Type, POSEntrySalesLine.Type::Customer);
            if not POSEntrySalesLine.IsEmpty() then
                TransactionTypeID := _ReceivingPaymentIDTok
            else
                if HasOnlyPayInOrPayOutLines(POSEntry) then begin
                    if POSEntry."Amount Incl. Tax" < 0 then
                        TransactionTypeID := _OutPaymentIDTok
                    else
                        TransactionTypeID := _InPaymentIDTok;
                end else
                    HasReturns := POSEntry."Amount Incl. Tax" < 0;
        end;

        if TransactionTypeID = '' then
            case true of
                HasSales and HasReturns:
                    TransactionTypeID := _CashSaleAndReturnIDTok;
                HasReturns:
                    TransactionTypeID := _ReturnPaymentIDTok;
                else
                    TransactionTypeID := _CashSaleIDTok;
            end;
        _TransactionTypes.Add(POSEntry."Entry No.", TransactionTypeID);
    end;

    local procedure IsPayInOrPayOut(var POSEntry: Record "NPR POS Entry"): Boolean
    begin
        exit(ClassifyTransaction(POSEntry) in [_OutPaymentIDTok, _InPaymentIDTok]);
    end;

    local procedure HasOnlyPayInOrPayOutLines(POSEntry: Record "NPR POS Entry"): Boolean
    var
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
    begin
        if POSEntry."Entry Type" <> POSEntry."Entry Type"::"Direct Sale" then
            exit(false);
        POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntrySalesLine.SetRange("Exclude from Posting", false);
        POSEntrySalesLine.SetRange(Type, POSEntrySalesLine.Type::Item);
        POSEntrySalesLine.SetFilter(Quantity, '<>0');
        if not POSEntrySalesLine.IsEmpty() then
            exit(false);
        POSEntrySalesLine.SetRange(Quantity);
        POSEntrySalesLine.SetRange(Type, POSEntrySalesLine.Type::Customer);
        if not POSEntrySalesLine.IsEmpty() then
            exit(false);
        POSEntrySalesLine.SetFilter(Type, '%1|%2', POSEntrySalesLine.Type::"G/L Account", POSEntrySalesLine.Type::Payout);
        exit(not POSEntrySalesLine.IsEmpty());
    end;

    local procedure ExportTransactionLines(POSEntry: Record "NPR POS Entry")
    var
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        AmountType: Text;
        ArtID: Text;
    begin
        POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntrySalesLine.SetRange("Exclude from Posting", false);
        POSEntrySalesLine.SetFilter(Type, '<>%1&<>%2', POSEntrySalesLine.Type::Comment, POSEntrySalesLine.Type::Rounding);
        POSEntrySalesLine.SetLoadFields("No.", Quantity, Description, "VAT %", "VAT Identifier", "VAT Bus. Posting Group", "VAT Prod. Posting Group", "Amount Incl. VAT (LCY)", "Amount Excl. VAT (LCY)");
        if not POSEntrySalesLine.FindSet() then
            exit;

        repeat
            if POSEntrySalesLine."Amount Incl. VAT (LCY)" < 0 then
                AmountType := 'D'
            else
                AmountType := 'C';
            ArtID := GetArtID(POSEntrySalesLine);

            SAFTXMLHelper.AddNewXMLNode('ctLine', '');

            SAFTXMLHelper.AppendXMLNode('nr', Format(POSEntry."Entry No."));
            SAFTXMLHelper.AppendXMLNode('lineID', Format(POSEntrySalesLine."Line No."));
            SAFTXMLHelper.AppendXMLNode('lineType', GetLineType(POSEntrySalesLine));
            SAFTXMLHelper.AppendXMLNode('artID', ArtID);
            SAFTXMLHelper.AppendXMLNode('qnt', Format(Abs(POSEntrySalesLine.Quantity), 0, 9));
            SAFTXMLHelper.AppendXMLNode('lineAmntIn', FormatAmount(Abs(POSEntrySalesLine."Amount Incl. VAT (LCY)")));
            SAFTXMLHelper.AppendXMLNode('lineAmntEx', FormatAmount(Abs(POSEntrySalesLine."Amount Excl. VAT (LCY)")));
            SAFTXMLHelper.AppendXMLNode('amntTp', AmountType);
            SAFTXMLHelper.AppendXMLNode('cashTransLineDescr', POSEntrySalesLine.Description);

            SAFTXMLHelper.AddNewXMLNode('vat', '');
            SAFTXMLHelper.AppendXMLNode('vatCode', POSEntrySalesLine."VAT Identifier");
            SAFTXMLHelper.AppendXMLNode('vatPerc', Format(POSEntrySalesLine."VAT %", 0, 9));
            SAFTXMLHelper.AppendXMLNode('vatAmnt', FormatAmount(Abs(POSEntrySalesLine."Amount Incl. VAT (LCY)" - POSEntrySalesLine."Amount Excl. VAT (LCY)")));
            SAFTXMLHelper.AppendXMLNode('vatAmntTp', AmountType);
            SAFTXMLHelper.AppendXMLNode('vatBasAmnt', FormatAmount(Abs(POSEntrySalesLine."Amount Excl. VAT (LCY)")));
            SAFTXMLHelper.FinalizeXMLNode();

            SAFTXMLHelper.FinalizeXMLNode();

            RegisterArticle(ArtID, POSEntrySalesLine, POSEntry."Entry Date");
            RegisterVATCode(POSEntrySalesLine, POSEntry."Entry Date");
        until POSEntrySalesLine.Next() = 0;
    end;

    local procedure GetLineType(POSEntrySalesLine: Record "NPR POS Entry Sales Line"): Text
    var
        CustomerIDTok: Label 'LINE-CUSTOMER', Locked = true;
        CustomerTxt: Label 'Customer payment or deposit', Locked = true;
        GLAccountIDTok: Label 'LINE-GLACCOUNT', Locked = true;
        GLAccountTxt: Label 'G/L account', Locked = true;
        PayoutIDTok: Label 'LINE-PAYOUT', Locked = true;
        PayoutTxt: Label 'Payout', Locked = true;
        ReturnIDTok: Label 'LINE-RETURN', Locked = true;
        ReturnTxt: Label 'Returned item', Locked = true;
        RoundingIDTok: Label 'LINE-ROUNDING', Locked = true;
        RoundingTxt: Label 'Rounding', Locked = true;
        SaleIDTok: Label 'LINE-SALE', Locked = true;
        SaleTxt: Label 'Sold item', Locked = true;
        VoucherIDTok: Label 'LINE-VOUCHER', Locked = true;
        VoucherTxt: Label 'Voucher', Locked = true;
    begin
        case POSEntrySalesLine.Type of
            POSEntrySalesLine.Type::Item:
                begin
                    if POSEntrySalesLine.Quantity < 0 then begin
                        RegisterBasic(ReturnIDTok, '05', '', ReturnTxt);
                        exit(ReturnIDTok);
                    end;
                    RegisterBasic(SaleIDTok, '05', '', SaleTxt);
                    exit(SaleIDTok);
                end;
            POSEntrySalesLine.Type::"G/L Account":
                begin
                    RegisterBasic(GLAccountIDTok, '05', '', GLAccountTxt);
                    exit(GLAccountIDTok);
                end;
            POSEntrySalesLine.Type::Customer:
                begin
                    RegisterBasic(CustomerIDTok, '05', '', CustomerTxt);
                    exit(CustomerIDTok);
                end;
            POSEntrySalesLine.Type::Voucher:
                begin
                    RegisterBasic(VoucherIDTok, '05', '', VoucherTxt);
                    exit(VoucherIDTok);
                end;
            POSEntrySalesLine.Type::Payout:
                begin
                    RegisterBasic(PayoutIDTok, '05', '', PayoutTxt);
                    exit(PayoutIDTok);
                end;
        end;

        RegisterBasic(RoundingIDTok, '05', '', RoundingTxt);
        exit(RoundingIDTok);
    end;

    local procedure ExportRounding(POSEntry: Record "NPR POS Entry")
    var
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
    begin
        POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntrySalesLine.SetRange(Type, POSEntrySalesLine.Type::Rounding);
        POSEntrySalesLine.CalcSums("Amount Incl. VAT (LCY)");
        if POSEntrySalesLine."Amount Incl. VAT (LCY)" = 0 then
            exit;

        SAFTXMLHelper.AddNewXMLNode('rounding', '');
        SAFTXMLHelper.AppendXMLNode('roundingAmnt', FormatAmount(POSEntrySalesLine."Amount Incl. VAT (LCY)"));
        SAFTXMLHelper.FinalizeXMLNode();
    end;

    local procedure ExportPayments(POSEntry: Record "NPR POS Entry")
    var
        POSEntryPaymentLine: Record "NPR POS Entry Payment Line";
    begin
        POSEntryPaymentLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntryPaymentLine.SetLoadFields("POS Payment Method Code", "Amount (LCY)");
        if not POSEntryPaymentLine.FindSet() then
            exit;

        repeat
            RegisterPaymentType(POSEntryPaymentLine."POS Payment Method Code");

            SAFTXMLHelper.AddNewXMLNode('payment', '');

            SAFTXMLHelper.AppendXMLNode('paymentType', POSEntryPaymentLine."POS Payment Method Code");
            SAFTXMLHelper.AppendXMLNode('paidAmnt', FormatAmount(POSEntryPaymentLine."Amount (LCY)"));
            SAFTXMLHelper.AppendXMLNode('empID', GetEmpID(POSEntry."Salesperson Code"));
            if _BasicPredefinedIDs.Get(POSEntryPaymentLine."POS Payment Method Code") in ['12002', '12003', '12011'] then
                SAFTXMLHelper.AppendXMLNode('paymentRefID', GetEFTTransactionID(POSEntry, POSEntryPaymentLine));

            SAFTXMLHelper.FinalizeXMLNode();
        until POSEntryPaymentLine.Next() = 0;
    end;

    local procedure RegisterPaymentType(POSPaymentMethodCode: Code[10])
    var
        POSPaymentMethod: Record "NPR POS Payment Method";
        BasicDesc: Text;
    begin
        if _BasicIDs.Contains(POSPaymentMethodCode) then
            exit;

        if not POSPaymentMethod.Get(POSPaymentMethodCode) then
            Clear(POSPaymentMethod);
        BasicDesc := POSPaymentMethod.Description;
        if BasicDesc = '' then
            BasicDesc := POSPaymentMethodCode;
        RegisterBasic(POSPaymentMethodCode, '12', GetPredefinedPaymentID(GetSAFTPaymentType(POSPaymentMethod, POSPaymentMethodCode)), BasicDesc);
    end;

    local procedure GetSAFTPaymentType(POSPaymentMethod: Record "NPR POS Payment Method"; POSPaymentMethodCode: Code[10]): Enum "NPR DK SAF-T Payment Type"
    var
        DKPOSPaymMethMapping: Record "NPR DK POS Paym. Meth. Mapping";
    begin
        if DKPOSPaymMethMapping.Get(POSPaymentMethodCode) then
            if DKPOSPaymMethMapping."SAF-T Payment Type" <> DKPOSPaymMethMapping."SAF-T Payment Type"::" " then
                exit(DKPOSPaymMethMapping."SAF-T Payment Type");

        if POSPaymentMethod.Code = '' then
            exit(Enum::"NPR DK SAF-T Payment Type"::Other);

        case POSPaymentMethod."Processing Type" of
            POSPaymentMethod."Processing Type"::CASH:
                exit(Enum::"NPR DK SAF-T Payment Type"::Cash);
            POSPaymentMethod."Processing Type"::VOUCHER,
            POSPaymentMethod."Processing Type"::"FOREIGN VOUCHER":
                exit(Enum::"NPR DK SAF-T Payment Type"::"Gift Token");
            POSPaymentMethod."Processing Type"::CHECK:
                exit(Enum::"NPR DK SAF-T Payment Type"::Check);
            POSPaymentMethod."Processing Type"::EFT:
                exit(Enum::"NPR DK SAF-T Payment Type"::"Credit Card");
        end;

        exit(Enum::"NPR DK SAF-T Payment Type"::Other);
    end;

    local procedure GetPredefinedPaymentID(SAFTPaymentType: Enum "NPR DK SAF-T Payment Type"): Text
    begin
        case SAFTPaymentType of
            SAFTPaymentType::Cash:
                exit('12001');
            SAFTPaymentType::"Debit Card":
                exit('12002');
            SAFTPaymentType::"Credit Card":
                exit('12003');
            SAFTPaymentType::"Bank Account":
                exit('12004');
            SAFTPaymentType::"Gift Token":
                exit('12005');
            SAFTPaymentType::"Customer Card":
                exit('12006');
            SAFTPaymentType::Loyalty:
                exit('12007');
            SAFTPaymentType::"Bottle Deposit":
                exit('12008');
            SAFTPaymentType::Check:
                exit('12009');
            SAFTPaymentType::"Credit Note":
                exit('12010');
            SAFTPaymentType::"Mobile Phone App":
                exit('12011');
        end;

        exit('12999');
    end;

    internal procedure IsPaymentReferenceRequired(POSPaymentMethodCode: Code[10]): Boolean
    var
        POSPaymentMethod: Record "NPR POS Payment Method";
    begin
        if not POSPaymentMethod.Get(POSPaymentMethodCode) then
            Clear(POSPaymentMethod);
        exit(GetPredefinedPaymentID(GetSAFTPaymentType(POSPaymentMethod, POSPaymentMethodCode)) in ['12002', '12003', '12011']);
    end;

    internal procedure GetEFTTransactionID(POSEntry: Record "NPR POS Entry"; POSEntryPaymentLine: Record "NPR POS Entry Payment Line"): Text
    var
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
    begin
        EFTTransactionRequest.SetCurrentKey("Sales Ticket No.", "Sales Line No.");
        EFTTransactionRequest.SetRange("Sales Ticket No.", POSEntry."Document No.");
        EFTTransactionRequest.SetRange("Sales Line No.", POSEntryPaymentLine."Line No.");
        EFTTransactionRequest.SetRange("Register No.", POSEntry."POS Unit No.");
        EFTTransactionRequest.SetRange(Successful, true);
        EFTTransactionRequest.SetLoadFields("External Transaction ID", "Reference Number Output", "Authorisation Number");
        if not EFTTransactionRequest.FindLast() then
            exit('');

        if EFTTransactionRequest."External Transaction ID" <> '' then
            exit(EFTTransactionRequest."External Transaction ID");
        if EFTTransactionRequest."Reference Number Output" <> '' then
            exit(EFTTransactionRequest."Reference Number Output");
        exit(EFTTransactionRequest."Authorisation Number");
    end;

    local procedure GetCertificateData(CertificateThumbprint: Text): Text
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        PublicCertificate: Text;
        CertificateData: Text;
        Position: Integer;
        LF: Text[1];
        CurrentCertificateUnreadableErr: Label 'The %1 with thumbprint %2 in %3 cannot be read with the %4, so the sales signed with it cannot be exported with their certificate. Correct the %4 and export again.', Comment = '%1 = Signing Certificate field caption, %2 = certificate thumbprint, %3 = DK Fiscalization Setup table caption, %4 = Signing Certificate Password field caption';
    begin
        if _CertificateDataByThumbprint.Get(CertificateThumbprint, CertificateData) then
            exit(CertificateData);

        if not DKFiscalizationSetup.Get() then
            Clear(DKFiscalizationSetup);
        if DKFiscalizationSetup.GetPublicSigningCertificate(CertificateThumbprint, PublicCertificate) then begin
            LF[1] := 10;
            CertificateData := '-----BEGIN CERTIFICATE-----' + LF;
            Position := 1;
            while Position <= StrLen(PublicCertificate) do begin
                CertificateData += CopyStr(PublicCertificate, Position, 64) + LF;
                Position += 64;
            end;
            CertificateData += '-----END CERTIFICATE-----';
        end else begin
            if (CertificateThumbprint <> '') and (CertificateThumbprint = DKFiscalizationSetup."Signing Certificate Thumbprint") then begin
                DKFiscalizationSetup.CalcFields("Signing Certificate");
                if DKFiscalizationSetup."Signing Certificate".HasValue() then
                    Error(CurrentCertificateUnreadableErr, DKFiscalizationSetup.FieldCaption("Signing Certificate"), CertificateThumbprint, DKFiscalizationSetup.TableCaption(), DKFiscalizationSetup.FieldCaption("Signing Certificate Password"));
            end;
            if CertificateThumbprint <> '' then
                _MissingCertificateThumbprints.Add(CertificateThumbprint);
        end;
        _CertificateDataByThumbprint.Add(CertificateThumbprint, CertificateData);
        exit(CertificateData);
    end;

    local procedure FinalizeExport(var SAFTExportLine: Record "NPR DK SAF-T Cash Export Line"; SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header")
    var
        SAFTExportMgt: Codeunit "NPR DK SAF-T Cash Export Mgt.";
        TypeHelper: Codeunit "Type Helper";
    begin
        SAFTExportLine.Get(SAFTExportLine.ID, SAFTExportLine."Line No.");
        SAFTExportLine.LockTable();

        SAFTXMLHelper.ExportXMLDocument(SAFTExportLine, SAFTExportHeader);

        SAFTExportLine.Validate(Status, SAFTExportLine.Status::Completed);
        SAFTExportLine.Validate(Progress, 10000);
        SAFTExportLine.Validate("Created Date/Time", TypeHelper.GetCurrentDateTimeInUserTimeZone());
        SAFTExportLine.Modify(true);

        Commit();

        SAFTExportHeader.Get(SAFTExportHeader.ID);
        SAFTExportMgt.UpdateExportStatus(SAFTExportHeader);
        SAFTExportMgt.LogSuccess(SAFTExportLine);
        if _MissingCertificateThumbprints.Count() > 0 then
            SAFTExportMgt.LogMissingCertificates(SAFTExportLine, _MissingCertificateThumbprints);
    end;

    local procedure GetCountryISOCode(CountryCode: Code[10]): Code[2]
    var
        Country: Record "Country/Region";
    begin
        if not Country.Get(CountryCode) then
            exit('');

        if Country."ISO Code" <> '' then
            exit(Country."ISO Code");

        exit('');
    end;

    local procedure CombineWithSpace(FirstString: Text; SecondString: Text; MaxLength: Integer) Result: Text
    begin
        Result := FirstString;
        if (Result <> '') and (SecondString <> '') then
            Result += ' ';
        Result += SecondString;
        if MaxLength <> 0 then
            Result := CopyStr(Result, 1, MaxLength);

        exit(Result);
    end;

    local procedure FormatDate(DateToFormat: Date): Text
    begin
        exit(Format(DateToFormat, 0, 9));
    end;

    local procedure FormatAmount(AmountToFormat: Decimal): Text
    begin
        exit(Format(AmountToFormat, 0, 9))
    end;

    local procedure FormatVATRegNo(VATRegistrationNo: Text[20]): Text
    begin
        if VATRegistrationNo = '' then
            exit('');

        exit(StrSubstNo('%1MVA', VATRegistrationNo));
    end;

    local procedure CheckGuiAllowedAndUpdateWindow()
    begin
        if GuiAllowed() then begin
            RecNo += 1;
            Window.Update(2, Round(RecNo / TotalRecNo * 10000, 1));
        end;
    end;

    var
        CompanyInformation: Record "Company Information";
        SAFTXMLHelper: Codeunit "NPR DK SAF-T XML Helper";
        Window: Dialog;
        RecNo: Integer;
        TotalRecNo: Integer;
        _ArticlesXMLNode: XmlElement;
        _BasicsXMLNode: XmlElement;
        _VATCodeDetailsXMLNode: XmlElement;
        _VATCodeDates: Dictionary of [Code[20], Date];
        _VATCodeDescs: Dictionary of [Code[20], Text];
        _VATCodeStandardCodes: Dictionary of [Code[20], Text];
        _RegisteredArticles: Dictionary of [Text, Text];
        _RegisteredArticleDates: Dictionary of [Text, Date];
        _ExistingItems: Dictionary of [Code[20], Boolean];
        _BasicIDs: List of [Text];
        _BasicTypes: Dictionary of [Text, Text];
        _BasicPredefinedIDs: Dictionary of [Text, Text];
        _BasicDescs: Dictionary of [Text, Text];
        _CertificateDataByThumbprint: Dictionary of [Text, Text];
        _MissingCertificateThumbprints: List of [Text];
        _ActionTypeNames: Text;
        _EmployeesXMLNode: XmlElement;
        _SystemEmployeeUsed: Boolean;
        _SystemEmployeeIDTok: Label 'SYSTEM', Locked = true;
        _TransactionTypes: Dictionary of [Integer, Text];
        _CashSaleIDTok: Label 'TRANS-CASHSALE', Locked = true;
        _CashSaleTxt: Label 'Cash sale', Locked = true;
        _CashSaleAndReturnIDTok: Label 'TRANS-SALERETURN', Locked = true;
        _CashSaleAndReturnTxt: Label 'Cash sale and return', Locked = true;
        _CreditSaleAndReturnIDTok: Label 'TRANS-CREDITSALERETURN', Locked = true;
        _CreditSaleAndReturnTxt: Label 'Credit sale and return', Locked = true;
        _CreditSaleIDTok: Label 'TRANS-CREDITSALE', Locked = true;
        _CreditSaleTxt: Label 'Credit sale', Locked = true;
        _InPaymentIDTok: Label 'TRANS-INPAYMENT', Locked = true;
        _InPaymentTxt: Label 'In payment', Locked = true;
        _OutPaymentIDTok: Label 'TRANS-OUTPAYMENT', Locked = true;
        _OutPaymentTxt: Label 'Out payment', Locked = true;
        _ReceivingPaymentIDTok: Label 'TRANS-RECEIVEPAYMENT', Locked = true;
        _ReceivingPaymentTxt: Label 'Receiving payment', Locked = true;
        _ReturnPaymentIDTok: Label 'TRANS-RETURN', Locked = true;
        _ReturnPaymentTxt: Label 'Return payment', Locked = true;
}