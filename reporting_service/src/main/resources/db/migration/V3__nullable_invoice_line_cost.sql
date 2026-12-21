-- Allow unknown sale-time cost to stay NULL instead of collapsing into ₹0.
ALTER TABLE invoice_lines ALTER COLUMN cost_price_minor DROP NOT NULL;
