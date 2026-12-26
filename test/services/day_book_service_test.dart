import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/services/day_book_service.dart';

void main() {
  test(
    'combines invoice payments, paid expenses, till movements, and opening balances',
    () {
      final day = DateTime(2026, 4, 10, 10, 0);
      final sale = InvoiceModel(
        id: 's1',
        invoiceType: InvoiceType.sales,
        invoiceNumber: 'INV-0001',
        customerId: 'c1',
        customerName: 'Asha',
        status: InvoiceStatus.paid,
        grandTotal: 1000,
        amountPaid: 1000,
        payments: [
          PaymentRecord(
            id: 'p1',
            amount: 600,
            method: 'upi',
            date: day.add(const Duration(hours: 1)),
          ),
          PaymentRecord(
            id: 'p2',
            amount: 400,
            method: 'cash',
            date: day.add(const Duration(hours: 2)),
          ),
        ],
        invoiceDate: day,
        dueDate: day,
        createdAt: day,
        updatedAt: day,
      );
      final paidExpense = ExpenseModel(
        id: 'e1',
        category: ExpenseCategory.rent,
        amount: 100,
        taxAmount: 18,
        status: ExpenseStatus.paid,
        paymentMethod: 'cash',
        expenseDate: day,
        paidAt: day.add(const Duration(hours: 3)),
        createdAt: day,
        updatedAt: day,
      );
      final unpaidExpense = ExpenseModel(
        id: 'e2',
        category: ExpenseCategory.utilities,
        amount: 500,
        status: ExpenseStatus.unpaid,
        expenseDate: day,
        createdAt: day,
        updatedAt: day,
      );
      final session = RegisterSessionModel(
        id: 'r1',
        registerName: 'Counter 1',
        movements: [
          CashMovement(
            id: 'm1',
            amount: -50,
            reason: 'Tea',
            at: day.add(const Duration(hours: 4)),
          ),
          CashMovement(
            id: 'm2',
            amount: 200,
            reason: 'Float top-up',
            at: day.add(const Duration(hours: 5)),
          ),
        ],
        openedAt: day,
      );

      final report = DayBookService.build(
        date: day,
        invoices: [sale],
        expenses: [paidExpense, unpaidExpense],
        sessions: [session],
        openingBalances: const {'cash': 1000},
      );

      // Entries: 2 payments + 1 paid expense + 2 till movements (unpaid skipped)
      expect(report.entries, hasLength(5));
      expect(report.totalInflow, closeTo(1200, 0.0001));
      expect(report.totalOutflow, closeTo(168, 0.0001));

      final cash = report.accounts.firstWhere((a) => a.account == 'cash');
      // 1000 opening + 400 sale + 200 float - 118 expense - 50 payout = 1432
      expect(cash.closing, closeTo(1432, 0.0001));
      final upi = report.accounts.firstWhere((a) => a.account == 'upi');
      expect(upi.closing, closeTo(600, 0.0001));
    },
  );
}
