codeunit 85722 "NPR NO SAF-T Cash File Tests"
{
    Subtype = Test;

    var
        _Assert: Codeunit Assert;
        _LibraryNOSAFTSchema: Codeunit "NPR Library NO SAF-T Schema";
        _LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        _LibraryPurchase: Codeunit "Library - Purchase";
        _LibrarySales: Codeunit "Library - Sales";
        _LibraryUtility: Codeunit "Library - Utility";
        _UnsignedSalesQuestion: Text;
        _SenderPostalAddressTxt: Label '/s:auditfile/s:header/s:auditfileSender/s:postalAddress', Locked = true;
        _CompanyPostalAddressTxt: Label '/s:auditfile/s:company/s:postalAddress', Locked = true;
        _CustSupPostalAddressTxt: Label '/s:auditfile/s:company/s:customersSuppliers/s:customerSupplier[s:custSupName=''%1'' and s:custSupType=''%2'']/s:postalAddress', Locked = true;
        _SenderStreetAddressTxt: Label '/s:auditfile/s:header/s:auditfileSender/s:streetAddress', Locked = true;
        _CompanyStreetAddressTxt: Label '/s:auditfile/s:company/s:streetAddress', Locked = true;
        _CustSupStreetAddressTxt: Label '/s:auditfile/s:company/s:customersSuppliers/s:customerSupplier[s:custSupName=''%1'' and s:custSupType=''%2'']/s:streetAddress', Locked = true;
        _EmployeeTxt: Label '/s:auditfile/s:company/s:employees/s:employee[s:empID=''%1'']', Locked = true;
        _CashTransactionTxt: Label '/s:auditfile/s:company/s:location/s:cashregister[s:registerID=''%1'']/s:cashtransaction[s:transID=''%2'']', Locked = true;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StreetAddressOverflowUsesPluralElementInEveryContext()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] The XSD names the address line 2 of every streetAddress additionalAddressDetails (plural), the sender included.

        // [GIVEN] Every exported party has an address longer than 100 characters
        SetupParties(SenderVendor, Customer, Vendor, true, true, true);

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] Every streetAddress carries the overflow in additionalAddressDetails
        VerifyStreetAddressOverflow(Document, NamespaceManager, _SenderStreetAddressTxt, 'sender');
        VerifyStreetAddressOverflow(Document, NamespaceManager, _CompanyStreetAddressTxt, 'company');
        VerifyStreetAddressOverflow(Document, NamespaceManager, StrSubstNo(_CustSupStreetAddressTxt, Customer.Name, 'Customer'), 'customer');
        VerifyStreetAddressOverflow(Document, NamespaceManager, StrSubstNo(_CustSupStreetAddressTxt, Vendor.Name, 'Supplier'), 'vendor');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PostalAddressWithoutCityIsOmitted()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] city is mandatory in the optional postalAddress, so a party without a city gets no postalAddress.

        // [GIVEN] No exported party has a city
        SetupParties(SenderVendor, Customer, Vendor, false, false, true);

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] No context has a postalAddress, but every context keeps its streetAddress
        VerifyPostalAddressOmitted(Document, NamespaceManager, Customer, Vendor);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PostalAddressWithoutPostCodeIsOmitted()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] postalCode is mandatory in the optional postalAddress, so a party without a post code gets no postalAddress.

        // [GIVEN] No exported party has a post code
        SetupParties(SenderVendor, Customer, Vendor, false, true, false);

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] No context has a postalAddress, but every context keeps its streetAddress
        VerifyPostalAddressOmitted(Document, NamespaceManager, Customer, Vendor);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CompletePostalAddressHasCityAndPostalCode()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] A party with city and post code keeps its postalAddress with both mandatory children.

        // [GIVEN] Every exported party has a city and a post code
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] Every context has one postalAddress with city and postalCode
        VerifyCompletePostalAddress(Document, NamespaceManager, _SenderPostalAddressTxt, 'sender');
        VerifyCompletePostalAddress(Document, NamespaceManager, _CompanyPostalAddressTxt, 'company');
        VerifyCompletePostalAddress(Document, NamespaceManager, StrSubstNo(_CustSupPostalAddressTxt, Customer.Name, 'Customer'), 'customer');
        VerifyCompletePostalAddress(Document, NamespaceManager, StrSubstNo(_CustSupPostalAddressTxt, Vendor.Name, 'Supplier'), 'vendor');

        // [THEN] The street addresses hold the same city and postalCode
        VerifyCityAndPostalCode(Document, NamespaceManager, _SenderStreetAddressTxt, 'sender');
        VerifyCityAndPostalCode(Document, NamespaceManager, _CompanyStreetAddressTxt, 'company');
        VerifyCityAndPostalCode(Document, NamespaceManager, StrSubstNo(_CustSupStreetAddressTxt, Customer.Name, 'Customer'), 'customer');
        VerifyCityAndPostalCode(Document, NamespaceManager, StrSubstNo(_CustSupStreetAddressTxt, Vendor.Name, 'Supplier'), 'vendor');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SpecialCharactersInTextAreEscapedOnce()
    var
        CompanyInformation: Record "Company Information";
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        StreetNameNode: XmlNode;
    begin
        // [SCENARIO] Text with &, < and > must be escaped once by the XML writer, so a reader gets the original value back.

        // [GIVEN] The company address contains &, < and >
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CompanyInformation.Get();
        CompanyInformation.Address := 'Storgata 1 & 3 <B>';
        CompanyInformation.Modify();

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] The company street name reads back exactly as entered
        _Assert.IsTrue(Document.SelectSingleNode(_CompanyStreetAddressTxt + '/s:streetname', NamespaceManager, StreetNameNode), 'The company streetAddress must have a streetname.');
        _Assert.AreEqual('Storgata 1 & 3 <B>', StreetNameNode.AsXmlElement().InnerText(), 'The street name must be escaped exactly once.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HeaderCommentUsesSchemaElementName()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] The XSD names the header comment headerComment.

        // [GIVEN] An export with a header comment
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFileWithHeaderComment(Document, NamespaceManager, 'Annual export');

        // [THEN] The header holds the comment in headerComment
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, '/s:auditfile/s:header/s:headerComment[.=''Annual export'']'), 'The header must hold the comment in headerComment.');
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, '/s:auditfile/s:header/s:eaderComment'), 'The header must not use eaderComment.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmployeeUsesEmpIDElement()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] The XSD identifies an employee by empID, which the empIDKey of the file refers to.

        // [GIVEN] A salesperson
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CreateSalesperson(Salesperson, 'Ola Nordmann');

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] The employee is identified by empID and no employee uses emplID
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, StrSubstNo(_EmployeeTxt, Salesperson.Code)), 'The employee must be identified by empID.');
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, '/s:auditfile/s:company/s:employees/s:employee/s:emplID'), 'No employee may use emplID.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmployeeWithoutLastNameUsesSalespersonNameAsSurName()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EmployeePath: Text;
    begin
        // [SCENARIO] surName is mandatory, so a salesperson without an employee last name exports the salesperson name as surName.

        // [GIVEN] A salesperson without a linked employee
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CreateSalesperson(Salesperson, 'Ola Nordmann');

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] The employee has one surName with the salesperson name and no firstName
        EmployeePath := StrSubstNo(_EmployeeTxt, Salesperson.Code);
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, EmployeePath + '/s:surName[.=''Ola Nordmann'']'), 'The employee must have the salesperson name as surName.');
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, EmployeePath + '/s:firstName'), 'The employee must not have a firstName without an employee first name.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmployeeWithoutLinkedEmployeeHasDateOfEntry()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] dateOfEntry is mandatory, so a salesperson without a linked employee exports the date the salesperson was created.

        // [GIVEN] A salesperson without a linked employee
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CreateSalesperson(Salesperson, 'Ola Nordmann');

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] The employee has the salesperson creation date as dateOfEntry
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, StrSubstNo(_EmployeeTxt, Salesperson.Code) + StrSubstNo('/s:dateOfEntry[.=''%1'']', Format(DT2Date(Salesperson.SystemCreatedAt), 0, 9))), 'The employee must have the salesperson creation date as dateOfEntry.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmployeeWithoutAnyNameUsesSalespersonCodeAsSurName()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] surName is mandatory, so a salesperson without any name exports its code as surName.

        // [GIVEN] A salesperson without a name and without a linked employee
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CreateSalesperson(Salesperson, '');

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] The employee has the salesperson code as surName
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, StrSubstNo(_EmployeeTxt, Salesperson.Code) + StrSubstNo('/s:surName[.=''%1'']', Salesperson.Code)), 'The employee must have the salesperson code as surName.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmployeeWithNamesUsesFirstNameAndSurName()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        Employee: Record Employee;
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EmployeePath: Text;
    begin
        // [SCENARIO] A salesperson linked to an employee with first and last name exports both names.

        // [GIVEN] A salesperson linked to an employee Kari Hansen
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CreateSalesperson(Salesperson, 'Kari H.');
        Employee.Init();
        Employee."No." := CopyStr(_LibraryUtility.GenerateGUID(), 1, MaxStrLen(Employee."No."));
        Employee."First Name" := 'Kari';
        Employee."Last Name" := 'Hansen';
        Employee."Salespers./Purch. Code" := Salesperson.Code;
        Employee.Insert();
        Employee.Find();

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] The employee has the date and time it was created
        _Assert.AreNotEqual(0DT, Employee.SystemCreatedAt, 'The employee must have a creation date and time.');
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_EmployeeTxt, Salesperson.Code) + StrSubstNo('[s:dateOfEntry=''%1'' and s:timeOfEntry=''%2'']', Format(DT2Date(Employee.SystemCreatedAt), 0, 9), Format(DT2Time(Employee.SystemCreatedAt), 0, 9)));

        // [THEN] The employee has firstName Kari and surName Hansen
        EmployeePath := StrSubstNo(_EmployeeTxt, Salesperson.Code);
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, EmployeePath + '/s:firstName[.=''Kari'']'), 'The employee must have the employee first name.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, EmployeePath + '/s:surName[.=''Hansen'']'), 'The employee must have the employee last name as surName.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnlinkedSalespersonAfterLinkedOneHasDateOfEntry()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        Employee: Record Employee;
        LinkedSalesperson: Record "Salesperson/Purchaser";
        UnlinkedSalesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EmployeePath: Text;
    begin
        // [SCENARIO] The employee of one salesperson must not affect the next salesperson, who has no linked employee.

        // [GIVEN] A salesperson linked to an employee, followed by a salesperson without a linked employee
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CreateSalesperson(LinkedSalesperson, 'Kari H.');
        CreateSalesperson(UnlinkedSalesperson, 'Ola Nordmann');
        _Assert.IsTrue(LinkedSalesperson.Code < UnlinkedSalesperson.Code, 'The linked salesperson must be exported first.');
        Employee.Init();
        Employee."No." := CopyStr(_LibraryUtility.GenerateGUID(), 1, MaxStrLen(Employee."No."));
        Employee."First Name" := 'Kari';
        Employee."Last Name" := 'Hansen';
        Employee."Salespers./Purch. Code" := LinkedSalesperson.Code;
        Employee.Insert();

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] The unlinked salesperson has its own creation date and name, and nothing from the linked employee
        EmployeePath := StrSubstNo(_EmployeeTxt, UnlinkedSalesperson.Code);
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, EmployeePath + StrSubstNo('/s:dateOfEntry[.=''%1'']', Format(DT2Date(UnlinkedSalesperson.SystemCreatedAt), 0, 9))), 'The unlinked salesperson must have its own creation date as dateOfEntry.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, EmployeePath + '/s:surName[.=''Ola Nordmann'']'), 'The unlinked salesperson must have its own name as surName.');
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, EmployeePath + '/s:firstName'), 'The unlinked salesperson must not have the first name of the linked employee.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ControlCharactersAreRemovedFromText()
    var
        CompanyInformation: Record "Company Information";
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        StreetNameNode: XmlNode;
        Tab: Char;
        Noncharacter: Char;
        UnitSeparator: Char;
        VerticalTab: Char;
    begin
        // [SCENARIO] XML does not allow most control characters, and a BC server fails the whole export when one is written. al-runner writes them without an error, so the test checks the text itself.

        // [GIVEN] The company address contains two control characters and a noncharacter XML does not allow, a tab, which it does allow, and an ampersand
        Tab := 9;
        VerticalTab := 11;
        UnitSeparator := 31;
        Noncharacter := 65535;
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CompanyInformation.Get();
        CompanyInformation.Address := 'Stor' + Format(VerticalTab) + 'gata' + Format(Tab) + '1 &' + Format(UnitSeparator) + Format(Noncharacter) + ' 3';
        CompanyInformation.Modify();

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] Only the characters XML does not allow are removed
        _Assert.IsTrue(Document.SelectSingleNode(_CompanyStreetAddressTxt + '/s:streetname', NamespaceManager, StreetNameNode), 'The company streetAddress must have a streetname.');
        _Assert.AreEqual('Storgata' + Format(Tab) + '1 & 3', StreetNameNode.AsXmlElement().InnerText(), 'Only the control characters XML does not allow must be removed.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DateOfEntryWithoutCreationDateUsesPlaceholder()
    var
        GenerateSAFTCashFile: Codeunit "NPR Generate SAF-T Cash File";
    begin
        // [SCENARIO] dateOfEntry is mandatory. Records older than the system audit fields have no creation date, and Skatteetaten's technical description prescribes 0001-01-01 for an unavailable date.
        // A test cannot create a record without SystemCreatedAt, so it calls the formatting directly.

        // [THEN] A missing creation date gives the prescribed placeholder date and time, and a known one gives its own
        _Assert.AreEqual('0001-01-01', GenerateSAFTCashFile.FormatDateOfEntry(0DT), 'A missing creation date must give the placeholder date.');
        _Assert.AreEqual('2026-03-15', GenerateSAFTCashFile.FormatDateOfEntry(CreateDateTime(DMY2Date(15, 3, 2026), 120000T)), 'A known creation date must be exported.');
        _Assert.AreEqual('00:00:00', GenerateSAFTCashFile.FormatTimeOfEntry(0DT), 'A missing creation date must give the placeholder time.');
        _Assert.AreEqual('12:34:56', GenerateSAFTCashFile.FormatTimeOfEntry(CreateDateTime(DMY2Date(15, 3, 2026), 123456T)), 'A known creation time must be exported.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmployeeWithoutLastNameDoesNotRepeatFirstName()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        Employee: Record Employee;
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EmployeePath: Text;
    begin
        // [SCENARIO] The salesperson name used as surName already holds the full name, so firstName must not repeat a part of it.

        // [GIVEN] Salesperson Kari Hansen linked to an employee with first name Kari and no last name
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CreateSalesperson(Salesperson, 'Kari Hansen');
        Employee.Init();
        Employee."No." := CopyStr(_LibraryUtility.GenerateGUID(), 1, MaxStrLen(Employee."No."));
        Employee."First Name" := 'Kari';
        Employee."Salespers./Purch. Code" := Salesperson.Code;
        Employee.Insert();

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] The employee has the salesperson name as surName and no firstName
        EmployeePath := StrSubstNo(_EmployeeTxt, Salesperson.Code);
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, EmployeePath + '/s:surName[.=''Kari Hansen'']'), 'The employee must have the salesperson name as surName.');
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, EmployeePath + '/s:firstName'), 'The employee must not have a firstName next to the full salesperson name.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmployeeWithoutLastNameKeepsFirstNameMissingFromSalespersonName()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        Employee: Record Employee;
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EmployeePath: Text;
    begin
        // [SCENARIO] The first name must not be lost when the salesperson name used as surName does not contain it.

        // [GIVEN] Salesperson KH linked to an employee with first name Kari and no last name
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CreateSalesperson(Salesperson, 'KH');
        Employee.Init();
        Employee."No." := CopyStr(_LibraryUtility.GenerateGUID(), 1, MaxStrLen(Employee."No."));
        Employee."First Name" := 'Kari';
        Employee."Salespers./Purch. Code" := Salesperson.Code;
        Employee.Insert();

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] The employee has the salesperson name as surName and its own firstName
        EmployeePath := StrSubstNo(_EmployeeTxt, Salesperson.Code);
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, EmployeePath + '/s:surName[.=''KH'']'), 'The employee must have the salesperson name as surName.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, EmployeePath + '/s:firstName[.=''Kari'']'), 'The employee must keep its first name.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmployeeWithoutLastNameKeepsFirstNameFoundInsideAnotherWord()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        Employee: Record Employee;
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] A first name that is only a part of another word in the salesperson name must not be lost.

        // [GIVEN] Salesperson Hansen linked to an employee with first name An and no last name
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CreateSalesperson(Salesperson, 'Hansen');
        Employee.Init();
        Employee."No." := CopyStr(_LibraryUtility.GenerateGUID(), 1, MaxStrLen(Employee."No."));
        Employee."First Name" := 'An';
        Employee."Salespers./Purch. Code" := Salesperson.Code;
        Employee.Insert();

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] The employee keeps its first name next to the salesperson name
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_EmployeeTxt, Salesperson.Code) + '[s:firstName=''An'' and s:surName=''Hansen'']');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BlankMandatoryTextUsesNotAvailable()
    var
        Customer: Record Customer;
        GLAccount: Record "G/L Account";
        Item: Record Item;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        CustSupNameTxt: Label '/s:auditfile/s:company/s:customersSuppliers/s:customerSupplier[s:contact=''%1'']/s:custSupName[.=''NotAvailable'']', Locked = true;
    begin
        // [SCENARIO] custSupName, accDesc and artDesc are mandatory, and Skatteetaten's technical description prescribes NotAvailable for unavailable mandatory text.

        // [GIVEN] A customer, a vendor, a posting G/L account and an item without a name or description
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        Customer.Name := '';
        Customer.Contact := Customer."No.";
        Customer.Modify();
        Vendor.Name := '';
        Vendor.Contact := Vendor."No.";
        Vendor.Modify();
        GLAccount.Init();
        GLAccount."No." := CopyStr(_LibraryUtility.GenerateGUID(), 1, MaxStrLen(GLAccount."No."));
        GLAccount."Account Type" := GLAccount."Account Type"::Posting;
        GLAccount.Insert();
        Item.Init();
        Item."No." := CopyStr(_LibraryUtility.GenerateGUID(), 1, MaxStrLen(Item."No."));
        Item.Insert();

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] Each of them has NotAvailable in the mandatory element
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, StrSubstNo(CustSupNameTxt, Customer."No.")), 'A customer without a name must have NotAvailable as custSupName.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, StrSubstNo(CustSupNameTxt, Vendor."No.")), 'A vendor without a name must have NotAvailable as custSupName.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, StrSubstNo('/s:auditfile/s:company/s:generalLedger/s:ledgerAccount[s:accID=''%1'']/s:accDesc[.=''NotAvailable'']', GLAccount."No.")), 'A G/L account without a name must have NotAvailable as accDesc.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, StrSubstNo('/s:auditfile/s:company/s:articles/s:article[s:artID=''%1'']/s:artDesc[.=''NotAvailable'']', Item."No.")), 'An item without a description must have NotAvailable as artDesc.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CompleteMasterDataFileMatchesSchema()
    var
        CompanyInformation: Record "Company Information";
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        Employee: Record Employee;
        GLAccount: Record "G/L Account";
        Item: Record Item;
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        CountryCode: Code[10];
        CustSupTxt: Label '/s:auditfile/s:company/s:customersSuppliers/s:customerSupplier[s:custSupID=''%1'']', Locked = true;
    begin
        // [SCENARIO] A master data file with every element the export can write is valid against the official XSD.

        // [GIVEN] A sender, company, customer and vendor with every exported field filled, and an address, name and contact longer than the XSD allows
        SetupParties(SenderVendor, Customer, Vendor, true, true, true);
        CountryCode := GetNorway();
        CompanyInformation.Get();
        CompanyInformation.Name := CopyStr(PadStr('Firma ', MaxStrLen(CompanyInformation.Name), 'X'), 1, MaxStrLen(CompanyInformation.Name));
        CompanyInformation."Name 2" := 'AS';
        CompanyInformation.County := 'Oslo';
        CompanyInformation."Country/Region Code" := CountryCode;
        CompanyInformation.Modify();
        FillVendor(SenderVendor, CountryCode, '666666666');
        FillVendor(Vendor, CountryCode, '777777777');
        Customer."VAT Registration No." := '888888888';
        Customer.Name := CopyStr(PadStr('Kunde ', MaxStrLen(Customer.Name), 'X'), 1, MaxStrLen(Customer.Name));
        Customer."Name 2" := 'AS';
        Customer.Contact := CopyStr(PadStr('Ola Nordmann ', MaxStrLen(Customer.Contact), 'X'), 1, MaxStrLen(Customer.Contact));
        Customer."Phone No." := '+47 22 00 00 00';
        Customer."Fax No." := '+47 22 00 00 01';
        Customer."E-Mail" := 'ola@example.com';
        Customer."Home Page" := 'https://example.com';
        Customer.County := 'Oslo';
        Customer."Country/Region Code" := CountryCode;
        Customer.Modify();

        // [GIVEN] A salesperson linked to an employee with a first and a last name, a posting G/L account and an item
        CreateSalesperson(Salesperson, 'Kari Hansen');
        Employee.Init();
        Employee."No." := CopyStr(_LibraryUtility.GenerateGUID(), 1, MaxStrLen(Employee."No."));
        Employee."First Name" := 'Kari';
        Employee."Last Name" := 'Hansen';
        Employee."Salespers./Purch. Code" := Salesperson.Code;
        Employee.Insert();
        CreateGLAccount(GLAccount, 'Kontanter');
        CreateItem(Item, 'Kaffe');

        // [WHEN] The master data SAF-T file is generated with a header comment
        GenerateMasterDataFileWithHeaderComment(Document, NamespaceManager, 'Full file');

        // [THEN] The file holds every element of the setup, so none of them escapes the validation
        VerifyOneNode(Document, NamespaceManager, '/s:auditfile/s:header/s:headerComment');
        VerifyOneNode(Document, NamespaceManager, '/s:auditfile/s:header/s:auditfileSender/s:taxRegIdent');
        VerifyOneNode(Document, NamespaceManager, _SenderPostalAddressTxt + '/s:additionalAddressDetail');
        VerifyOneNode(Document, NamespaceManager, _CompanyPostalAddressTxt + '/s:additionalAddressDetails');
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(CustSupTxt, Customer."VAT Registration No.") + '[s:contact and s:telephone and s:fax and s:eMail and s:website and s:taxRegistrationCountry and s:taxRegIdent and s:streetAddress]/s:postalAddress[s:additionalAddressDetails and s:region and s:country]');
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(CustSupTxt, Vendor."VAT Registration No.") + '[s:contact and s:telephone and s:fax and s:eMail and s:website and s:taxRegistrationCountry and s:taxRegIdent and s:streetAddress]/s:postalAddress[s:additionalAddressDetails and s:region and s:country]');
        VerifyOneNode(Document, NamespaceManager, StrSubstNo('/s:auditfile/s:company/s:generalLedger/s:ledgerAccount[s:accID=''%1'']', GLAccount."No."));
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_EmployeeTxt, Salesperson.Code) + '[s:firstName and s:surName]');
        VerifyOneNode(Document, NamespaceManager, StrSubstNo('/s:auditfile/s:company/s:articles/s:article[s:artID=''%1'']', Item."No."));

        // [THEN] The file validates against the Skatteetaten schema
        _LibraryNOSAFTSchema.AssertMatchesSchema(Document);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure MasterDataFileWithBlankFieldsMatchesSchema()
    var
        CompanyInformation: Record "Company Information";
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        GLAccount: Record "G/L Account";
        Item: Record Item;
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] A master data file for records with blank fields is valid against the official XSD.

        // [GIVEN] Parties without city and post code, no name on the sender, company, customer and vendor, no VAT registration number on the company, and a salesperson, a G/L account and an item without a name or description
        SetupParties(SenderVendor, Customer, Vendor, false, false, false);
        CompanyInformation.Get();
        CompanyInformation.Name := '';
        CompanyInformation."VAT Registration No." := '';
        CompanyInformation.Modify();
        SenderVendor.Name := '';
        SenderVendor.Modify();
        Customer.Name := '';
        Customer.Modify();
        Vendor.Name := '';
        Vendor.Modify();
        CreateSalesperson(Salesperson, '');
        CreateGLAccount(GLAccount, '');
        CreateItem(Item, '');

        // [WHEN] The master data SAF-T file is generated
        GenerateMasterDataFile(Document, NamespaceManager);

        // [THEN] The file validates against the Skatteetaten schema
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_EmployeeTxt, Salesperson.Code));
        VerifyOneNode(Document, NamespaceManager, '/s:auditfile/s:header/s:auditfileSender[s:companyName=''NotAvailable'']');
        VerifyOneNode(Document, NamespaceManager, '/s:auditfile/s:company[s:companyIdent=''NotAvailable'' and s:companyName=''NotAvailable'']');
        _LibraryNOSAFTSchema.AssertMatchesSchema(Document);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TransactionFileMatchesSchema()
    var
        POSUnit: Record "NPR POS Unit";
        SecondPOSUnit: Record "NPR POS Unit";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        RegisterTxt: Label '/s:auditfile/s:company/s:location[s:name and s:streetAddress/s:additionalAddressDetails]/s:cashregister[s:registerID=''%1'' and s:regDesc]', Locked = true;
    begin
        // [SCENARIO] A transaction file with stores, cash registers, events and cash transactions is valid against the official XSD.

        // [GIVEN] A POS store with two POS units; the first has a signed sale and a signed return, the second a signed sale
        CreatePOSStoreWithUnits(POSUnit, SecondPOSUnit);
        CreateSignedSale(POSUnit, 'NOSAFT-1', 125, 100, CreateDateTime(WorkDate(), 120000T));
        CreateSignedSale(POSUnit, 'NOSAFT-2', -62.5, -50, CreateDateTime(WorkDate(), 123000T));
        CreateSignedSale(SecondPOSUnit, 'NOSAFT-3', 0.01, 0.01, CreateDateTime(WorkDate(), 130000T));

        // [WHEN] The transaction SAF-T file is generated
        GenerateFile(Document, NamespaceManager, '', false);

        // [THEN] The file holds both cash registers with their events and signed transactions
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(RegisterTxt, POSUnit."No.") + '[count(s:event)=2 and count(s:cashtransaction)=2]');
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(RegisterTxt, SecondPOSUnit."No.") + '[count(s:event)=1 and count(s:cashtransaction)=1]');
        VerifyCityAndPostalCode(Document, NamespaceManager, StrSubstNo('/s:auditfile/s:company/s:location[s:cashregister/s:registerID=''%1'']/s:streetAddress', POSUnit."No."), 'store');
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-1') + '[s:amntTp=''C'' and s:signature=''SIGNATURE-NOSAFT-1'' and s:keyVersion=''1'']');
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-2') + '[s:amntTp=''D'' and s:signature=''SIGNATURE-NOSAFT-2'' and s:keyVersion=''1'']');

        // [THEN] The file validates against the Skatteetaten schema
        _LibraryNOSAFTSchema.AssertMatchesSchema(Document);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnsignedTransactionsUseNAAndMatchSchema()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SecondPOSUnit: Record "NPR POS Unit";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] signature and keyVersion are mandatory, and Skatteetaten's technical description allows NA for mandatory text that is not available.

        // [GIVEN] A signed sale, followed by a credit sale, which NO does not sign, a direct sale without an audit record and a direct sale whose audit record has no signature
        CreatePOSStoreWithUnits(POSUnit, SecondPOSUnit);
        CreateSignedSale(POSUnit, 'NOSAFT-SIGNED', 125, 100, CreateDateTime(WorkDate(), 113000T));
        CreateSale(POSEntry, POSUnit, POSEntry."Entry Type"::"Credit Sale", 'NOSAFT-CREDIT', 125, 100);
        CreateSale(POSEntry, POSUnit, POSEntry."Entry Type"::"Direct Sale", 'NOSAFT-NOLOG', 125, 100);
        CreateSale(POSEntry, POSUnit, POSEntry."Entry Type"::"Direct Sale", 'NOSAFT-NOSIGN', 125, 100);
        LogSaleEnd(POSEntry, '', CreateDateTime(WorkDate(), 120000T));

        // [WHEN] The transaction SAF-T file is generated
        GenerateFile(Document, NamespaceManager, '', false);

        // [THEN] The unsigned ones have NA as signature and keyVersion, and none of them repeats the signature of the signed sale
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-CREDIT') + '[s:signature=''NA'' and s:keyVersion=''NA'']');
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-NOLOG') + '[s:signature=''NA'' and s:keyVersion=''NA'']');
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-NOSIGN') + '[s:signature=''NA'' and s:keyVersion=''NA'']');

        // [THEN] The file validates against the Skatteetaten schema
        _LibraryNOSAFTSchema.AssertMatchesSchema(Document);
    end;

    [Test]
    [HandlerFunctions('DeclineUnsignedSalesConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnsignedDirectSalesOfNOUnitAreReportedBeforeExport()
    var
        POSEntry: Record "NPR POS Entry";
        POSAuditLog: Record "NPR POS Audit Log";
        ForeignPOSUnit: Record "NPR POS Unit";
        POSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        // [SCENARIO] A POS unit with the NO audit handler signs every direct sale, so an unsigned one means wrong setup or missing data, and the user must be told before the file is exported.

        // [GIVEN] A NO POS unit with a signed sale whose receipt was printed again, a credit sale, a direct sale without an audit record and a direct sale without a signature
        CreatePOSStoreWithUnits(POSUnit, ForeignPOSUnit);
        SetAuditHandler(POSUnit, CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        SetAuditHandler(ForeignPOSUnit, 'TEST_FOREIGN');
        CreateSignedSale(POSUnit, 'NOSAFT-SIGNED', 125, 100, CreateDateTime(WorkDate(), 113000T));
        POSEntry.SetRange("Fiscal No.", 'NOSAFT-SIGNED');
        POSEntry.FindFirst();
        LogUnsignedAction(POSEntry, POSAuditLog."Action Type"::RECEIPT_COPY, CreateDateTime(WorkDate(), 113500T));
        CreateSale(POSEntry, POSUnit, POSEntry."Entry Type"::"Credit Sale", 'NOSAFT-CREDIT', 125, 100);
        CreateSale(POSEntry, POSUnit, POSEntry."Entry Type"::"Direct Sale", 'NOSAFT-NOLOG', 125, 100);
        CreateSale(POSEntry, POSUnit, POSEntry."Entry Type"::"Direct Sale", 'NOSAFT-NOSIGN', 125, 100);
        LogSaleEnd(POSEntry, '', CreateDateTime(WorkDate(), 120000T));

        // [GIVEN] An unsigned direct sale on the day before and on the day after the period
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-BEFORE', WorkDate() - 1);
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-AFTER', WorkDate() + 1);

        // [GIVEN] An unsigned direct sale on a POS unit with another audit handler
        CreateSale(POSEntry, ForeignPOSUnit, POSEntry."Entry Type"::"Direct Sale", 'NOSAFT-FOREIGN', 125, 100);

        // [WHEN] The export is started and the user declines the question
        CreateExportHeader(SAFTExportHeader, '');
        _UnsignedSalesQuestion := '';
        Codeunit.Run(Codeunit::"NPR SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The question names the two unsigned direct sales of the NO POS unit and no other sale
        _Assert.IsTrue(_UnsignedSalesQuestion.Contains('NOSAFT-NOLOG'), 'A direct sale without an audit record must be reported.');
        _Assert.IsTrue(_UnsignedSalesQuestion.Contains('NOSAFT-NOSIGN'), 'A direct sale whose audit record has no signature must be reported.');
        _Assert.IsFalse(_UnsignedSalesQuestion.Contains('NOSAFT-SIGNED'), 'A signed sale must not be reported.');
        _Assert.IsFalse(_UnsignedSalesQuestion.Contains('NOSAFT-CREDIT'), 'A credit sale is not signed by design and must not be reported.');
        _Assert.IsFalse(_UnsignedSalesQuestion.Contains('NOSAFT-FOREIGN'), 'A sale of a POS unit with another audit handler must not be reported.');
        _Assert.IsFalse(_UnsignedSalesQuestion.Contains('NOSAFT-BEFORE'), 'A sale before the period must not be reported.');
        _Assert.IsFalse(_UnsignedSalesQuestion.Contains('NOSAFT-AFTER'), 'A sale after the period must not be reported.');

        // [THEN] Nothing is exported
        SAFTExportHeader.Find();
        _Assert.AreEqual(SAFTExportHeader.Status::"Not Started", SAFTExportHeader.Status, 'The export must not start when the user declines.');
    end;

    [Test]
    [HandlerFunctions('DeclineUnsignedSalesConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure QuestionListsTenUnsignedSalesAndCountsTheRest()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SecondPOSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
        SaleNo: Integer;
    begin
        // [SCENARIO] The question lists ten unsigned sales, and counts the others of all POS units.

        // [GIVEN] Six unsigned direct sales on each of two NO POS units
        CreatePOSStoreWithUnits(POSUnit, SecondPOSUnit);
        SetAuditHandler(POSUnit, CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        SetAuditHandler(SecondPOSUnit, CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        for SaleNo := 1 to 6 do begin
            CreateSale(POSEntry, POSUnit, POSEntry."Entry Type"::"Direct Sale", CopyStr(StrSubstNo('NOSAFT-A%1', SaleNo), 1, 20), 125, 100);
            CreateSale(POSEntry, SecondPOSUnit, POSEntry."Entry Type"::"Direct Sale", CopyStr(StrSubstNo('NOSAFT-B%1', SaleNo), 1, 20), 125, 100);
        end;

        // [WHEN] The export is started and the user declines the question
        CreateExportHeader(SAFTExportHeader, '');
        _UnsignedSalesQuestion := '';
        Codeunit.Run(Codeunit::"NPR SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] Ten sales are listed and the other two are counted
        _Assert.AreEqual(10, _UnsignedSalesQuestion.Split('NOSAFT-').Count() - 1, 'Number of listed sales');
        _Assert.IsTrue(_UnsignedSalesQuestion.Contains('...and 2 more.'), 'The sales that are not listed must be counted.');
    end;

    [Test]
    [HandlerFunctions('DeclineUnsignedSalesConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SalesOfUnitWithoutAuditHandlerAreReportedBeforeExport()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        UnitWithoutProfile: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
    begin
        // [SCENARIO] A POS unit without an audit handler never signs its sales, but they are in the file, so the user must be told.

        // [GIVEN] An unsigned direct sale on a POS unit whose audit profile has no handler, and one on a POS unit without an audit profile
        CreatePOSStoreWithUnits(POSUnit, UnitWithoutProfile);
        SetAuditHandler(POSUnit, '');
        UnitWithoutProfile."POS Audit Profile" := '';
        UnitWithoutProfile.Modify();
        CreateSale(POSEntry, POSUnit, POSEntry."Entry Type"::"Direct Sale", 'NOSAFT-NOHANDLER', 125, 100);
        CreateSale(POSEntry, UnitWithoutProfile, POSEntry."Entry Type"::"Direct Sale", 'NOSAFT-NOPROFILE', 125, 100);

        // [WHEN] The export is started and the user declines the question
        CreateExportHeader(SAFTExportHeader, '');
        _UnsignedSalesQuestion := '';
        Codeunit.Run(Codeunit::"NPR SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The question names both sales
        _Assert.IsTrue(_UnsignedSalesQuestion.Contains('NOSAFT-NOHANDLER'), 'A sale of a POS unit with a blank audit handler must be reported.');
        _Assert.IsTrue(_UnsignedSalesQuestion.Contains('NOSAFT-NOPROFILE'), 'A sale of a POS unit without an audit profile must be reported.');
    end;

    [Test]
    [HandlerFunctions('DeclineUnsignedSalesConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ExportStartsWithoutQuestionWhenAllSalesAreSigned()
    var
        POSUnit: Record "NPR POS Unit";
        SecondPOSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        SAFTExportLine: Record "NPR SAF-T Cash Export Line";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] When every sale is signed, the user is not asked about unsigned sales and the export runs.

        // [GIVEN] Two NO POS units with signed sales only, one of them signed after midnight
        CreatePOSStoreWithUnits(POSUnit, SecondPOSUnit);
        SetAuditHandler(POSUnit, CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        SetAuditHandler(SecondPOSUnit, CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        CreateSignedSale(POSUnit, 'NOSAFT-1', 125, 100, CreateDateTime(WorkDate(), 113000T));
        CreateSignedSale(SecondPOSUnit, 'NOSAFT-2', 125, 100, CreateDateTime(WorkDate(), 114500T));
        CreateSignedSale(POSUnit, 'NOSAFT-3', 125, 100, CreateDateTime(WorkDate() + 1, 000100T));

        // [WHEN] The export is started
        CreateExportHeader(SAFTExportHeader, '');
        _UnsignedSalesQuestion := '';
        Codeunit.Run(Codeunit::"NPR SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] There is no question about unsigned sales and the export is completed
        _Assert.AreEqual('', _UnsignedSalesQuestion, 'The user must not be asked when all sales are signed.');
        SAFTExportHeader.Find();
        _Assert.AreEqual(SAFTExportHeader.Status::Completed, SAFTExportHeader.Status, 'The export must be completed.');

        // [THEN] The transaction file holds the sales
        FindTransactionLines(SAFTExportLine, SAFTExportHeader);
        ReadFile(SAFTExportLine, Document, NamespaceManager);
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-1'));
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_CashTransactionTxt, SecondPOSUnit."No.", 'NOSAFT-2'));
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-3'));
    end;

    [Test]
    [HandlerFunctions('AcceptConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ExportContinuesWhenUserAcceptsUnsignedSales()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SecondPOSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        SAFTExportLine: Record "NPR SAF-T Cash Export Line";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] Old unsigned sales must still be possible to export, so the export runs when the user accepts them.

        // [GIVEN] A NO POS unit with an unsigned direct sale
        CreatePOSStoreWithUnits(POSUnit, SecondPOSUnit);
        SetAuditHandler(POSUnit, CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        CreateSale(POSEntry, POSUnit, POSEntry."Entry Type"::"Direct Sale", 'NOSAFT-NOLOG', 125, 100);

        // [WHEN] The export is started and the user accepts the question
        CreateExportHeader(SAFTExportHeader, '');
        _UnsignedSalesQuestion := '';
        Codeunit.Run(Codeunit::"NPR SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The user was asked about the sale and the export is completed
        _Assert.IsTrue(_UnsignedSalesQuestion.Contains('NOSAFT-NOLOG'), 'The unsigned sale must be reported.');
        SAFTExportHeader.Find();
        _Assert.AreEqual(SAFTExportHeader.Status::Completed, SAFTExportHeader.Status, 'The export must be completed.');

        // [THEN] The sale is in the file without a signature
        FindTransactionLines(SAFTExportLine, SAFTExportHeader);
        ReadFile(SAFTExportLine, Document, NamespaceManager);
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-NOLOG') + '[s:signature=''NA'' and s:keyVersion=''NA'']');
    end;

    [Test]
    [HandlerFunctions('DeclineUnsignedSalesConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SplitByMonthStopsAtEndingDate()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SecondPOSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        SAFTExportLine: Record "NPR SAF-T Cash Export Line";
        LastDocument: XmlDocument;
        FirstDocument: XmlDocument;
        LastNamespaceManager: XmlNamespaceManager;
        FirstNamespaceManager: XmlNamespaceManager;
        MonthStart: Date;
    begin
        // [SCENARIO] endDate is the last day of the selection period, so an export split by month must not hold later sales. Earlier months still run to the end of the month.

        // [GIVEN] Sales on the last day of a month, on the 15th of the next month, which is the ending date, and on the 16th
        CreatePOSStoreWithUnits(POSUnit, SecondPOSUnit);
        SetAuditHandler(POSUnit, 'TEST_FOREIGN');
        MonthStart := CalcDate('<-CM>', WorkDate());
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-MONTHEND', MonthStart - 1);
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-LASTDAY', MonthStart + 14);
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-OUTSIDE', MonthStart + 15);

        // [WHEN] The export of that period is started, split by month
        CreateExportHeader(SAFTExportHeader, '');
        SAFTExportHeader."Starting Date" := MonthStart - 5;
        SAFTExportHeader."Ending Date" := MonthStart + 14;
        SAFTExportHeader."Split By Month" := true;
        SAFTExportHeader.Modify();
        Codeunit.Run(Codeunit::"NPR SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The first file runs from the starting date to the end of the month
        FindTransactionLines(SAFTExportLine, SAFTExportHeader);
        _Assert.AreEqual(2, SAFTExportLine.Count(), 'There must be one transaction file per month.');
        _Assert.AreEqual(MonthStart - 5, SAFTExportLine."Starting Date", 'The first file must start on the starting date.');
        _Assert.AreEqual(MonthStart - 1, SAFTExportLine."Ending Date", 'The first file must end on the last day of the month.');
        ReadFile(SAFTExportLine, FirstDocument, FirstNamespaceManager);
        VerifyOneNode(FirstDocument, FirstNamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-MONTHEND'));

        // [THEN] The last file stops at the ending date
        SAFTExportLine.Next();
        ReadFile(SAFTExportLine, LastDocument, LastNamespaceManager);
        VerifyOneNode(LastDocument, LastNamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-LASTDAY'));
        _Assert.AreEqual(0, CountNodes(LastDocument, LastNamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-OUTSIDE')), 'A sale after the ending date must not be exported.');
        _Assert.AreEqual(ClosingDate(MonthStart + 14), SAFTExportLine."Ending Date", 'The last file must end on the ending date.');
    end;

    [Test]
    [HandlerFunctions('DeclineUnsignedSalesConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SplitByMonthEndingOnMonthEndKeepsLastDay()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SecondPOSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        SAFTExportLine: Record "NPR SAF-T Cash Export Line";
        MonthEnd: Date;
        MonthStart: Date;
    begin
        // [SCENARIO] An export of one whole month, split by month, is one file that ends on the last day of the month.

        // [GIVEN] A sale on the last day of the month and one on the first day of the next month
        CreatePOSStoreWithUnits(POSUnit, SecondPOSUnit);
        SetAuditHandler(POSUnit, 'TEST_FOREIGN');
        MonthStart := CalcDate('<-CM>', WorkDate());
        MonthEnd := CalcDate('<CM>', WorkDate());
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-LASTDAY', MonthEnd);
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-OUTSIDE', MonthEnd + 1);

        // [WHEN] The export of the month is started, split by month
        CreateExportHeader(SAFTExportHeader, '');
        SAFTExportHeader."Starting Date" := MonthStart;
        SAFTExportHeader."Ending Date" := MonthEnd;
        SAFTExportHeader."Split By Month" := true;
        SAFTExportHeader.Modify();
        Codeunit.Run(Codeunit::"NPR SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] There is one transaction file, for the whole month
        FindTransactionLines(SAFTExportLine, SAFTExportHeader);
        _Assert.AreEqual(1, SAFTExportLine.Count(), 'There must be one transaction file.');
        _Assert.AreEqual(MonthStart, SAFTExportLine."Starting Date", 'The file must start on the first day of the month.');
        _Assert.AreEqual(ClosingDate(MonthEnd), SAFTExportLine."Ending Date", 'The file must end on the last day of the month.');
    end;

    [Test]
    [HandlerFunctions('DeclineUnsignedSalesConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SplitByDateStopsAtEndingDate()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SecondPOSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        SAFTExportLine: Record "NPR SAF-T Cash Export Line";
    begin
        // [SCENARIO] An export split by date has one file per day with sales, up to and including the ending date.

        // [GIVEN] A sale on each of three days
        CreatePOSStoreWithUnits(POSUnit, SecondPOSUnit);
        SetAuditHandler(POSUnit, 'TEST_FOREIGN');
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-DAY1', WorkDate());
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-DAY2', WorkDate() + 1);
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-OUTSIDE', WorkDate() + 2);

        // [WHEN] The export of the first two days is started, split by date
        CreateExportHeader(SAFTExportHeader, '');
        SAFTExportHeader."Ending Date" := WorkDate() + 1;
        SAFTExportHeader."Split By Month" := false;
        SAFTExportHeader."Split By Date" := true;
        SAFTExportHeader.Modify();
        Codeunit.Run(Codeunit::"NPR SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] There is one transaction file per day of the period
        FindTransactionLines(SAFTExportLine, SAFTExportHeader);
        _Assert.AreEqual(2, SAFTExportLine.Count(), 'There must be one transaction file per day.');
        _Assert.AreEqual(WorkDate(), SAFTExportLine."Ending Date", 'The first file must end on the first day.');
        SAFTExportLine.Next();
        _Assert.AreEqual(ClosingDate(WorkDate() + 1), SAFTExportLine."Ending Date", 'The last file must end on the ending date.');
    end;

    [Test]
    [HandlerFunctions('DeclineUnsignedSalesConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RestartReportsUnsignedSalesOfAllSelectedLines()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SecondPOSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        SAFTExportLine: Record "NPR SAF-T Cash Export Line";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
        SAFTExportMgt: Codeunit "NPR SAF-T Cash Export Mgt.";
    begin
        // [SCENARIO] Restart generates the file again, so it asks about unsigned sales like Start does, for every selected line.

        // [GIVEN] A NO POS unit with an unsigned direct sale on each of four days
        CreatePOSStoreWithUnits(POSUnit, SecondPOSUnit);
        SetAuditHandler(POSUnit, CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-DAY1', WorkDate());
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-DAY2', WorkDate() + 1);
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-DAY3', WorkDate() + 2);
        CreateSaleOnDate(POSEntry, POSUnit, 'NOSAFT-MASTER', WorkDate() + 3);

        // [GIVEN] Failed export lines: transactions for the first three days and master data for the fourth
        CreateExportHeader(SAFTExportHeader, '');
        CreateExportLine(SAFTExportLine, SAFTExportHeader, 1, true, WorkDate() + 3);
        CreateExportLine(SAFTExportLine, SAFTExportHeader, 2, false, WorkDate());
        CreateExportLine(SAFTExportLine, SAFTExportHeader, 3, false, WorkDate() + 1);
        CreateExportLine(SAFTExportLine, SAFTExportHeader, 4, false, WorkDate() + 2);
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        SAFTExportLine.ModifyAll(Status, SAFTExportLine.Status::Failed);

        // [WHEN] The master data line and the first two transaction lines are restarted and the user declines the question
        SAFTExportLine.SetRange("Line No.", 1, 3);
        _UnsignedSalesQuestion := '';
        SAFTExportMgt.RestartTaskOnExportLine(SAFTExportLine);

        // [THEN] The question names the sales of the selected transaction lines only
        _Assert.IsTrue(_UnsignedSalesQuestion.Contains('NOSAFT-DAY1'), 'The unsigned sale of the first transaction line must be reported.');
        _Assert.IsTrue(_UnsignedSalesQuestion.Contains('NOSAFT-DAY2'), 'The unsigned sale of the second transaction line must be reported.');
        _Assert.IsFalse(_UnsignedSalesQuestion.Contains('NOSAFT-DAY3'), 'A line that is not selected must not be checked.');
        _Assert.IsFalse(_UnsignedSalesQuestion.Contains('NOSAFT-MASTER'), 'The master data file has no sales, so it must not be checked.');

        // [THEN] No line is generated again
        SAFTExportLine.FindSet();
        repeat
            _Assert.IsTrue(IsNullGuid(SAFTExportLine."Task ID"), 'No line must be restarted when the user declines.');
        until SAFTExportLine.Next() = 0;
    end;

    [Test]
    [HandlerFunctions('DeclineUnsignedSalesConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RestartGeneratesSelectedLinesWhenAllSalesAreSigned()
    var
        POSUnit: Record "NPR POS Unit";
        SecondPOSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        SAFTExportLine: Record "NPR SAF-T Cash Export Line";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
        SAFTExportMgt: Codeunit "NPR SAF-T Cash Export Mgt.";
    begin
        // [SCENARIO] Restart generates every selected line again when all sales are signed.

        // [GIVEN] A NO POS unit with a signed sale, and a failed master data line and a failed transaction line
        CreatePOSStoreWithUnits(POSUnit, SecondPOSUnit);
        SetAuditHandler(POSUnit, CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        CreateSignedSale(POSUnit, 'NOSAFT-1', 125, 100, CreateDateTime(WorkDate(), 113000T));
        CreateExportHeader(SAFTExportHeader, '');
        CreateExportLine(SAFTExportLine, SAFTExportHeader, 1, true, WorkDate());
        CreateExportLine(SAFTExportLine, SAFTExportHeader, 2, false, WorkDate());
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        SAFTExportLine.ModifyAll(Status, SAFTExportLine.Status::Failed);

        // [WHEN] Both lines are restarted
        _UnsignedSalesQuestion := '';
        SAFTExportMgt.RestartTaskOnExportLine(SAFTExportLine);

        // [THEN] There is no question about unsigned sales and both lines are completed
        _Assert.AreEqual('', _UnsignedSalesQuestion, 'The user must not be asked when all sales are signed.');
        SAFTExportLine.Reset();
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        SAFTExportLine.SetRange(Status, SAFTExportLine.Status::Completed);
        _Assert.AreEqual(2, SAFTExportLine.Count(), 'Both lines must be generated again.');
    end;

    [Test]
    [HandlerFunctions('AcceptConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RestartContinuesWhenUserAcceptsUnsignedSales()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SecondPOSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        SAFTExportLine: Record "NPR SAF-T Cash Export Line";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
        SAFTExportMgt: Codeunit "NPR SAF-T Cash Export Mgt.";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] Restart generates the line again when the user accepts the unsigned sales.

        // [GIVEN] A NO POS unit with an unsigned direct sale and a failed transaction line
        CreatePOSStoreWithUnits(POSUnit, SecondPOSUnit);
        SetAuditHandler(POSUnit, CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        CreateSale(POSEntry, POSUnit, POSEntry."Entry Type"::"Direct Sale", 'NOSAFT-NOLOG', 125, 100);
        CreateExportHeader(SAFTExportHeader, '');
        CreateExportLine(SAFTExportLine, SAFTExportHeader, 1, false, WorkDate());
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        SAFTExportLine.ModifyAll(Status, SAFTExportLine.Status::Failed);

        // [WHEN] The line is restarted and the user accepts the question
        _UnsignedSalesQuestion := '';
        SAFTExportMgt.RestartTaskOnExportLine(SAFTExportLine);

        // [THEN] The user was asked about the sale and the line is completed
        _Assert.IsTrue(_UnsignedSalesQuestion.Contains('NOSAFT-NOLOG'), 'The unsigned sale must be reported.');
        SAFTExportLine.Reset();
        SAFTExportLine.Get(SAFTExportHeader.ID, 1);
        _Assert.AreEqual(SAFTExportLine.Status::Completed, SAFTExportLine.Status, 'The line must be generated again.');

        // [THEN] The sale is in the file without a signature
        ReadFile(SAFTExportLine, Document, NamespaceManager);
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-NOLOG') + '[s:signature=''NA'' and s:keyVersion=''NA'']');
    end;

    [Test]
    [HandlerFunctions('DeclineUnsignedSalesConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RestartRequiresCompanyVATRegistrationNo()
    var
        CompanyInformation: Record "Company Information";
        Customer: Record Customer;
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        SAFTExportLine: Record "NPR SAF-T Cash Export Line";
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        SAFTExportMgt: Codeunit "NPR SAF-T Cash Export Mgt.";
    begin
        // [SCENARIO] The VAT registration number identifies the company the file is about, so Restart must not generate a file without it.

        // [GIVEN] A completed export line and a company without a VAT registration number
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CompanyInformation.Get();
        CompanyInformation."VAT Registration No." := '';
        CompanyInformation.Modify();
        CreateExportHeader(SAFTExportHeader, '');
        CreateExportLine(SAFTExportLine, SAFTExportHeader, 1, true, WorkDate());
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        SAFTExportLine.ModifyAll(Status, SAFTExportLine.Status::Completed);

        // [WHEN] The line is restarted
        asserterror SAFTExportMgt.RestartTaskOnExportLine(SAFTExportLine);

        // [THEN] The missing field is reported
        _Assert.ExpectedError(CompanyInformation.FieldCaption("VAT Registration No."));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ExportCheckRequiresCompanyVATRegistrationNo()
    var
        CompanyInformation: Record "Company Information";
        Customer: Record Customer;
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
    begin
        // [SCENARIO] The VAT registration number identifies the company the file is about, so the export must not start without it.

        // [GIVEN] A company without a VAT registration number
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CompanyInformation.Get();
        CompanyInformation."VAT Registration No." := '';
        CompanyInformation.Modify();
        CreateExportHeader(SAFTExportHeader, '');

        // [WHEN] The export is checked
        asserterror Codeunit.Run(Codeunit::"NPR SAF-T Cash Export Check", SAFTExportHeader);

        // [THEN] The missing field is reported
        _Assert.ExpectedError(CompanyInformation.FieldCaption("VAT Registration No."));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleFinishedAfterMidnightKeepsItsSignature()
    var
        POSUnit: Record "NPR POS Unit";
        SecondPOSUnit: Record "NPR POS Unit";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] A sale on the last day of the period can be finished and signed after midnight. Its signature is still the one of that sale.

        // [GIVEN] A sale dated on the last day of the period and signed on the next day
        CreatePOSStoreWithUnits(POSUnit, SecondPOSUnit);
        CreateSignedSale(POSUnit, 'NOSAFT-LATE', 125, 100, CreateDateTime(CalcDate('<+1D>', WorkDate()), 000100T));

        // [WHEN] The transaction SAF-T file is generated
        GenerateFile(Document, NamespaceManager, '', false);

        // [THEN] The transaction has its signature
        VerifyOneNode(Document, NamespaceManager, StrSubstNo(_CashTransactionTxt, POSUnit."No.", 'NOSAFT-LATE') + '[s:signature=''SIGNATURE-NOSAFT-LATE'' and s:keyVersion=''1'']');
        _LibraryNOSAFTSchema.AssertMatchesSchema(Document);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SchemaValidationRejectsWrongElementOrder()
    var
        Customer: Record Customer;
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EmpIDNode: XmlNode;
        SurNameNode: XmlNode;
    begin
        // [SCENARIO] The embedded schema actually checks content: a valid file is rejected as soon as two elements swap places.

        // [GIVEN] A valid master data file
        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CreateSalesperson(Salesperson, 'Ola Nordmann');
        GenerateMasterDataFile(Document, NamespaceManager);
        _LibraryNOSAFTSchema.AssertMatchesSchema(Document);

        // [GIVEN] The surName of an employee moved before the empID
        _Assert.IsTrue(Document.SelectSingleNode(StrSubstNo(_EmployeeTxt, Salesperson.Code) + '/s:surName', NamespaceManager, SurNameNode), 'The employee must have a surName.');
        _Assert.IsTrue(Document.SelectSingleNode(StrSubstNo(_EmployeeTxt, Salesperson.Code) + '/s:empID', NamespaceManager, EmpIDNode), 'The employee must have an empID.');
        SurNameNode.Remove();
        EmpIDNode.AddBeforeSelf(SurNameNode);

        // [WHEN] The file is validated
        asserterror _LibraryNOSAFTSchema.AssertMatchesSchema(Document);

        // [THEN] Validation fails and names the misplaced element
        _Assert.ExpectedError('surName');
    end;

    local procedure SetupParties(var SenderVendor: Record Vendor; var Customer: Record Customer; var Vendor: Record Vendor; LongAddress: Boolean; WithCity: Boolean; WithPostCode: Boolean)
    var
        CompanyInformation: Record "Company Information";
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Address: Text[100];
        Address2: Text[50];
        City: Text[30];
        PostCode: Code[20];
    begin
        BuildAddress(LongAddress, WithCity, WithPostCode, Address, Address2, City, PostCode);

        CompanyInformation.Get();
        CompanyInformation.Name := 'NOSAFT Company';
        CompanyInformation."Name 2" := '';
        CompanyInformation."VAT Registration No." := '999999999';
        CompanyInformation.Address := Address;
        CompanyInformation."Address 2" := Address2;
        CompanyInformation.City := City;
        CompanyInformation."Post Code" := PostCode;
        CompanyInformation.Modify();

        CreateVendorWithAddress(SenderVendor, Address, Address2, City, PostCode);
        CreateVendorWithAddress(Vendor, Address, Address2, City, PostCode);
        CreateCustomerWithAddress(Customer, Address, Address2, City, PostCode);

        if not NOFiscalizationSetup.Get() then begin
            NOFiscalizationSetup.Init();
            NOFiscalizationSetup.Insert();
        end;
        NOFiscalizationSetup."SAF-T Audit File Sender" := SenderVendor."No.";
        NOFiscalizationSetup."SAF-T Contact No." := 'NOSAFT';
        NOFiscalizationSetup.Modify();
    end;

    local procedure BuildAddress(LongAddress: Boolean; WithCity: Boolean; WithPostCode: Boolean; var Address: Text[100]; var Address2: Text[50]; var City: Text[30]; var PostCode: Code[20])
    begin
        if LongAddress then begin
            Address := CopyStr(PadStr('Storgata ', 100, 'X'), 1, MaxStrLen(Address));
            Address2 := 'Floor 3';
        end else begin
            Address := 'Storgata 1';
            Address2 := '';
        end;
        City := '';
        if WithCity then
            City := 'Oslo';
        PostCode := '';
        if WithPostCode then
            PostCode := '0150';
    end;

    local procedure CreateVendorWithAddress(var Vendor: Record Vendor; Address: Text[100]; Address2: Text[50]; City: Text[30]; PostCode: Code[20])
    begin
        _LibraryPurchase.CreateVendor(Vendor);
        Vendor.Name := CopyStr('NOSAFT ' + _LibraryUtility.GenerateGUID(), 1, MaxStrLen(Vendor.Name));
        Vendor."Name 2" := '';
        Vendor.Address := Address;
        Vendor."Address 2" := Address2;
        Vendor.City := City;
        Vendor."Post Code" := PostCode;
        Vendor.Blocked := Vendor.Blocked::" ";
        Vendor.Modify();
    end;

    local procedure CreateCustomerWithAddress(var Customer: Record Customer; Address: Text[100]; Address2: Text[50]; City: Text[30]; PostCode: Code[20])
    begin
        _LibrarySales.CreateCustomer(Customer);
        Customer.Name := CopyStr('NOSAFT ' + _LibraryUtility.GenerateGUID(), 1, MaxStrLen(Customer.Name));
        Customer."Name 2" := '';
        Customer.Address := Address;
        Customer."Address 2" := Address2;
        Customer.City := City;
        Customer."Post Code" := PostCode;
        Customer.Blocked := Customer.Blocked::" ";
        Customer.Modify();
    end;

    local procedure CreateSalesperson(var Salesperson: Record "Salesperson/Purchaser"; Name: Text[50])
    begin
        _LibrarySales.CreateSalesperson(Salesperson);
        Salesperson.Name := Name;
        Salesperson.Modify();
    end;

    local procedure GenerateMasterDataFile(var Document: XmlDocument; var NamespaceManager: XmlNamespaceManager)
    begin
        GenerateFile(Document, NamespaceManager, '', true);
    end;

    local procedure GenerateMasterDataFileWithHeaderComment(var Document: XmlDocument; var NamespaceManager: XmlNamespaceManager; HeaderComment: Text)
    begin
        GenerateFile(Document, NamespaceManager, HeaderComment, true);
    end;

    local procedure GenerateFile(var Document: XmlDocument; var NamespaceManager: XmlNamespaceManager; HeaderComment: Text; MasterData: Boolean)
    var
        SAFTExportHeader: Record "NPR SAF-T Cash Export Header";
        SAFTExportLine: Record "NPR SAF-T Cash Export Line";
    begin
        CreateExportHeader(SAFTExportHeader, HeaderComment);
        CreateExportLine(SAFTExportLine, SAFTExportHeader, 10000, MasterData, WorkDate());

        Codeunit.Run(Codeunit::"NPR Generate SAF-T Cash File", SAFTExportLine);

        SAFTExportLine.Get(SAFTExportHeader.ID, 10000);
        ReadFile(SAFTExportLine, Document, NamespaceManager);
    end;

    local procedure ReadFile(SAFTExportLine: Record "NPR SAF-T Cash Export Line"; var Document: XmlDocument; var NamespaceManager: XmlNamespaceManager)
    var
        InStr: InStream;
    begin
        SAFTExportLine.CalcFields("SAF-T File");
        _Assert.IsTrue(SAFTExportLine."SAF-T File".HasValue(), 'The export line must hold the SAF-T file.');
        SAFTExportLine."SAF-T File".CreateInStream(InStr, TextEncoding::UTF8);
        _Assert.IsTrue(XmlDocument.ReadFrom(InStr, Document), 'The SAF-T file must be well-formed XML.');
        NamespaceManager.NameTable(Document.NameTable());
        NamespaceManager.AddNamespace('s', _LibraryNOSAFTSchema.SAFTNamespace());
    end;

    local procedure CreateExportHeader(var SAFTExportHeader: Record "NPR SAF-T Cash Export Header"; HeaderComment: Text)
    begin
        SAFTExportHeader.Init();
        SAFTExportHeader."Starting Date" := WorkDate();
        SAFTExportHeader."Ending Date" := WorkDate();
        SAFTExportHeader."Header Comment" := CopyStr(HeaderComment, 1, MaxStrLen(SAFTExportHeader."Header Comment"));
        SAFTExportHeader.Insert(true);
    end;

    local procedure CreateExportLine(var SAFTExportLine: Record "NPR SAF-T Cash Export Line"; SAFTExportHeader: Record "NPR SAF-T Cash Export Header"; LineNo: Integer; MasterData: Boolean; PeriodDate: Date)
    begin
        SAFTExportLine.Init();
        SAFTExportLine.ID := SAFTExportHeader.ID;
        SAFTExportLine."Line No." := LineNo;
        SAFTExportLine."Master Data" := MasterData;
        SAFTExportLine."Starting Date" := PeriodDate;
        SAFTExportLine."Ending Date" := PeriodDate;
        SAFTExportLine.Insert();
    end;

    local procedure FindTransactionLines(var SAFTExportLine: Record "NPR SAF-T Cash Export Line"; SAFTExportHeader: Record "NPR SAF-T Cash Export Header")
    begin
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        SAFTExportLine.SetRange("Master Data", false);
        SAFTExportLine.FindSet();
    end;

    local procedure SetAuditHandler(POSUnit: Record "NPR POS Unit"; AuditHandler: Code[20])
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
    begin
        POSAuditProfile.Get(POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Handler" := AuditHandler;
        POSAuditProfile.Modify();
    end;

    local procedure GetNorway(): Code[10]
    var
        CountryRegion: Record "Country/Region";
    begin
        if not CountryRegion.Get('NO') then begin
            CountryRegion.Init();
            CountryRegion.Code := 'NO';
            CountryRegion.Insert();
        end;
        CountryRegion."ISO Code" := 'NO';
        CountryRegion.Modify();
        exit(CountryRegion.Code);
    end;

    local procedure FillVendor(var Vendor: Record Vendor; CountryCode: Code[10]; VATRegistrationNo: Text[20])
    begin
        Vendor."VAT Registration No." := VATRegistrationNo;
        Vendor.Name := CopyStr(PadStr('Leverandor ', MaxStrLen(Vendor.Name), 'X'), 1, MaxStrLen(Vendor.Name));
        Vendor."Name 2" := 'AS';
        Vendor.Contact := CopyStr(PadStr('Kari Nordmann ', MaxStrLen(Vendor.Contact), 'X'), 1, MaxStrLen(Vendor.Contact));
        Vendor."Phone No." := '+47 22 00 00 02';
        Vendor."Fax No." := '+47 22 00 00 03';
        Vendor."E-Mail" := 'kari@example.com';
        Vendor."Home Page" := 'https://example.com';
        Vendor.County := 'Oslo';
        Vendor."Country/Region Code" := CountryCode;
        Vendor.Modify();
    end;

    local procedure CreateGLAccount(var GLAccount: Record "G/L Account"; Name: Text[50])
    begin
        GLAccount.Init();
        GLAccount."No." := CopyStr(_LibraryUtility.GenerateGUID(), 1, MaxStrLen(GLAccount."No."));
        GLAccount.Name := Name;
        GLAccount."Account Type" := GLAccount."Account Type"::Posting;
        GLAccount.Insert();
    end;

    local procedure CreateItem(var Item: Record Item; Description: Text[50])
    begin
        Item.Init();
        Item."No." := CopyStr(_LibraryUtility.GenerateGUID(), 1, MaxStrLen(Item."No."));
        Item.Description := Description;
        Item.Insert();
    end;

    local procedure CreatePOSStoreWithUnits(var POSUnit: Record "NPR POS Unit"; var SecondPOSUnit: Record "NPR POS Unit")
    var
        CompanyInformation: Record "Company Information";
        Customer: Record Customer;
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSetup: Record "NPR POS Setup";
        POSStore: Record "NPR POS Store";
        SenderVendor: Record Vendor;
        Vendor: Record Vendor;
    begin
        // The export commits, so the sales of earlier tests are still there.
        POSEntry.DeleteAll();
        POSAuditLog.DeleteAll();

        SetupParties(SenderVendor, Customer, Vendor, false, true, true);
        CompanyInformation.Get();

        _LibraryPOSMasterData.CreatePOSSetup(POSSetup);
        _LibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
        _LibraryPOSMasterData.CreatePOSStore(POSStore, POSPostingProfile.Code);
        POSStore.Name := CopyStr(PadStr('Butikk ', MaxStrLen(POSStore.Name), 'X'), 1, MaxStrLen(POSStore.Name));
        POSStore."Name 2" := CopyStr(PadStr('Oslo ', MaxStrLen(POSStore."Name 2"), 'X'), 1, MaxStrLen(POSStore."Name 2"));
        POSStore.Address := CopyStr(PadStr('Storgata ', MaxStrLen(POSStore.Address), 'X'), 1, MaxStrLen(POSStore.Address));
        POSStore."Address 2" := CopyStr(PadStr('Floor ', MaxStrLen(POSStore."Address 2"), '3'), 1, MaxStrLen(POSStore."Address 2"));
        POSStore."Post Code" := CompanyInformation."Post Code";
        POSStore.City := CompanyInformation.City;
        POSStore.County := 'Oslo';
        POSStore."Country/Region Code" := GetNorway();
        POSStore.Modify();
        CreateNamedPOSUnit(POSUnit, POSStore.Code, POSPostingProfile.Code, 'Kasse 1');
        CreateNamedPOSUnit(SecondPOSUnit, POSStore.Code, POSPostingProfile.Code, 'Kasse 2');
    end;

    local procedure CreateNamedPOSUnit(var POSUnit: Record "NPR POS Unit"; POSStoreCode: Code[10]; POSPostingProfileCode: Code[20]; Name: Text[50])
    begin
        _LibraryPOSMasterData.CreatePOSUnit(POSUnit, POSStoreCode, POSPostingProfileCode);
        POSUnit.Name := Name;
        POSUnit.Modify();
    end;

    local procedure CreateSignedSale(POSUnit: Record "NPR POS Unit"; FiscalNo: Code[20]; AmountInclTax: Decimal; AmountExclTax: Decimal; LoggedAt: DateTime)
    var
        POSEntry: Record "NPR POS Entry";
    begin
        CreateSale(POSEntry, POSUnit, POSEntry."Entry Type"::"Direct Sale", FiscalNo, AmountInclTax, AmountExclTax);
        LogSaleEnd(POSEntry, 'SIGNATURE-' + FiscalNo, LoggedAt);
    end;

    local procedure CreateSale(var POSEntry: Record "NPR POS Entry"; POSUnit: Record "NPR POS Unit"; EntryType: Option; FiscalNo: Code[20]; AmountInclTax: Decimal; AmountExclTax: Decimal)
    begin
        // No library helper creates a finished fiscal POS entry without running a full POS sale.
        Clear(POSEntry);
        POSEntry.Init();
        POSEntry."POS Store Code" := POSUnit."POS Store Code";
        POSEntry."POS Unit No." := POSUnit."No.";
        POSEntry."Entry Type" := EntryType;
        POSEntry."Entry Date" := WorkDate();
        POSEntry."Starting Time" := 115500T;
        POSEntry."Fiscal No." := FiscalNo;
        POSEntry."Amount Incl. Tax" := AmountInclTax;
        POSEntry."Amount Excl. Tax" := AmountExclTax;
        POSEntry.Insert();
    end;

    local procedure CreateSaleOnDate(var POSEntry: Record "NPR POS Entry"; POSUnit: Record "NPR POS Unit"; FiscalNo: Code[20]; EntryDate: Date)
    begin
        CreateSale(POSEntry, POSUnit, POSEntry."Entry Type"::"Direct Sale", FiscalNo, 125, 100);
        POSEntry."Entry Date" := EntryDate;
        POSEntry.Modify();
    end;

    local procedure LogSaleEnd(POSEntry: Record "NPR POS Entry"; Signature: Text; LoggedAt: DateTime)
    var
        POSAuditLog: Record "NPR POS Audit Log";
        OutStr: OutStream;
    begin
        // The POS logs a grand total without a signature for the same sale, just before the sale end.
        LogUnsignedAction(POSEntry, POSAuditLog."Action Type"::GRANDTOTAL, LoggedAt);

        // al-runner refuses the RSA signing of the NO audit handler, so the audit record is inserted with a fixed signature.
        POSAuditLog.Init();
        POSAuditLog."Record ID" := POSEntry.RecordId();
        POSAuditLog."Table ID" := Database::"NPR POS Entry";
        POSAuditLog."Action Type" := POSAuditLog."Action Type"::DIRECT_SALE_END;
        POSAuditLog."Acted on POS Entry No." := POSEntry."Entry No.";
        POSAuditLog."Acted on POS Entry Fiscal No." := POSEntry."Fiscal No.";
        POSAuditLog."Acted on POS Unit No." := POSEntry."POS Unit No.";
        POSAuditLog."Active Salesperson Code" := 'NOSAFT';
        POSAuditLog."Log Timestamp" := LoggedAt;
        if Signature <> '' then begin
            POSAuditLog."Electronic Signature".CreateOutStream(OutStr, TextEncoding::UTF8);
            OutStr.WriteText(Signature);
        end;
        POSAuditLog.Insert();
    end;

    local procedure LogUnsignedAction(POSEntry: Record "NPR POS Entry"; ActionType: Option; LoggedAt: DateTime)
    var
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        POSAuditLog.Init();
        POSAuditLog."Record ID" := POSEntry.RecordId();
        POSAuditLog."Table ID" := Database::"NPR POS Entry";
        POSAuditLog."Action Type" := ActionType;
        POSAuditLog."Acted on POS Entry No." := POSEntry."Entry No.";
        POSAuditLog."Acted on POS Entry Fiscal No." := POSEntry."Fiscal No.";
        POSAuditLog."Acted on POS Unit No." := POSEntry."POS Unit No.";
        POSAuditLog."Log Timestamp" := LoggedAt;
        POSAuditLog.Insert();
    end;

    local procedure VerifyOneNode(Document: XmlDocument; NamespaceManager: XmlNamespaceManager; XPath: Text)
    begin
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, XPath), StrSubstNo('Number of nodes at %1', XPath));
    end;

    local procedure VerifyPostalAddressOmitted(Document: XmlDocument; NamespaceManager: XmlNamespaceManager; Customer: Record Customer; Vendor: Record Vendor)
    begin
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, _SenderPostalAddressTxt), 'The sender must not have a postalAddress without city and postalCode.');
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, _CompanyPostalAddressTxt), 'The company must not have a postalAddress without city and postalCode.');
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, StrSubstNo(_CustSupPostalAddressTxt, Customer.Name, 'Customer')), 'The customer must not have a postalAddress without city and postalCode.');
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, StrSubstNo(_CustSupPostalAddressTxt, Vendor.Name, 'Supplier')), 'The vendor must not have a postalAddress without city and postalCode.');

        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, '/s:auditfile/s:header/s:auditfileSender/s:streetAddress'), 'The sender must keep its streetAddress.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, '/s:auditfile/s:company/s:streetAddress'), 'The company must keep its streetAddress.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, StrSubstNo(_CustSupStreetAddressTxt, Customer.Name, 'Customer')), 'The customer must keep its streetAddress.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, StrSubstNo(_CustSupStreetAddressTxt, Vendor.Name, 'Supplier')), 'The vendor must keep its streetAddress.');
    end;

    local procedure VerifyCompletePostalAddress(Document: XmlDocument; NamespaceManager: XmlNamespaceManager; PostalAddressPath: Text; Context: Text)
    begin
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, PostalAddressPath), StrSubstNo('The %1 must have one postalAddress.', Context));
        VerifyCityAndPostalCode(Document, NamespaceManager, PostalAddressPath, Context);
    end;

    local procedure VerifyCityAndPostalCode(Document: XmlDocument; NamespaceManager: XmlNamespaceManager; AddressPath: Text; Context: Text)
    begin
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, AddressPath + '/s:city[.=''Oslo'']'), StrSubstNo('The %1 address must have the city Oslo.', Context));
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, AddressPath + '/s:postalCode[.=''0150'']'), StrSubstNo('The %1 address must have the postal code 0150.', Context));
    end;

    local procedure VerifyStreetAddressOverflow(Document: XmlDocument; NamespaceManager: XmlNamespaceManager; StreetAddressPath: Text; Context: Text)
    begin
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, StreetAddressPath + '/s:additionalAddressDetails'), StrSubstNo('The %1 streetAddress must use additionalAddressDetails.', Context));
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, StreetAddressPath + '/s:additionalAddressDetail'), StrSubstNo('The %1 streetAddress must not use additionalAddressDetail.', Context));
    end;

    local procedure CountNodes(Document: XmlDocument; NamespaceManager: XmlNamespaceManager; XPath: Text): Integer
    var
        Nodes: XmlNodeList;
    begin
        Document.SelectNodes(XPath, NamespaceManager, Nodes);
        exit(Nodes.Count());
    end;

    [ConfirmHandler]
    procedure DeclineUnsignedSalesConfirmHandler(Question: Text[1024]; var Reply: Boolean)
    begin
        Reply := not Question.Contains('without a digital signature');
        if not Reply then
            _UnsignedSalesQuestion += Question;
    end;

    [ConfirmHandler]
    procedure AcceptConfirmHandler(Question: Text[1024]; var Reply: Boolean)
    begin
        Reply := true;
        if Question.Contains('without a digital signature') then
            _UnsignedSalesQuestion += Question;
    end;
}
