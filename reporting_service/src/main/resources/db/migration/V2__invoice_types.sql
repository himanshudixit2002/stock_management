-- Distinguish credit notes from sales invoices and debit notes from purchase bills.
-- Keeps existing rows defaulted cleanly to 'sales' / 'purchase'.
ALTER TABLE invoices ADD COLUMN invoice_type VARCHAR(24) NOT NULL DEFAULT 'sales';
ALTER TABLE purchase_bills ADD COLUMN bill_type VARCHAR(24) NOT NULL DEFAULT 'purchase';
