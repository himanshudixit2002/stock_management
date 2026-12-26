import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/register_session_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/register_session_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/default_location.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/money_input.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/sheet_fields.dart';
import '../../widgets/show_sheet.dart';
import '../billing/widgets/desk_tools.dart';

/// Till shifts: what is open now, and what every past shift counted.
class RegisterSessionListScreen extends StatefulWidget {
  const RegisterSessionListScreen({super.key, this.tabs});

  /// The other ways to look into the Day book, of which this is one.
  final Widget? tabs;

  @override
  State<RegisterSessionListScreen> createState() =>
      _RegisterSessionListScreenState();
}

class _RegisterSessionListScreenState extends State<RegisterSessionListScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<RegisterSessionProvider>().initialize(
          companyId: companyId,
        );
      }
    });
  }

  Future<void> _openShift() async {
    final nameController = TextEditingController(
      text: defaultStockLocation(context.read<SettingsProvider>()),
    );
    final floatController = TextEditingController();

    final confirmed = await showSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => SheetFields(
        controllers: [nameController, floatController],
        child: SlideUpSheet(
          title: 'Open a shift',
          subtitle: 'Count the cash in the drawer before the first sale.',
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              14,
              20,
              MediaQuery.viewInsetsOf(sheetCtx).bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Counter'),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('shift-float'),
                  controller: floatController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: amountInput,
                  decoration: InputDecoration(
                    labelText: 'Cash in the drawer now',
                    prefixText: '${Money.symbolOf(context, listen: false)} ',
                    helperText: 'We check it when you close.',
                  ),
                ),
                const SizedBox(height: 18),
                ShimmerButton(
                  label: 'Open shift',
                  onPressed: () => Navigator.pop(sheetCtx, true),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final registerName = nameController.text.trim();
    final float = readAmount(floatController.text) ?? 0;
    if (confirmed != true || !mounted) return;

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<RegisterSessionProvider>();
    final session = await provider.openSession(
      registerName: registerName,
      openingFloat: float,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (session != null) {
      showSuccessSnackBar(context, '${session.registerName} is open.');
    } else {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'Could not open the shift.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewRegisterSessions,
      featureName: 'Shifts',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<RegisterSessionProvider>();
    final symbol = Money.symbolOf(context);
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageRegisterSessions) ??
          false,
    );

    final open = provider.openSessions;
    final closed = provider.sessions.where((s) => !s.isOpen).toList();
    final shortfalls = closed.where((s) => s.variance < -0.01).length;

    return AppScreenScaffold(
      icon: Icons.savings_rounded,
      title: widget.tabs == null ? 'Shifts' : 'Day book',
      subtitle: open.isEmpty ? 'No shift open' : '${open.length} open',
      isLoading: provider.isLoading && provider.sessions.isEmpty,
      floatingActionButton: canManage && provider.sessions.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: _openShift,
              icon: const Icon(Icons.lock_open_rounded),
              label: const Text('Open shift'),
            )
          : null,
      body: Desk.of(context) && provider.sessions.isNotEmpty
          ? _table(provider, open, closed, shortfalls, symbol)
          : ResponsiveCenter(
              maxWidth: Responsive.formMaxWidth(context),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  Responsive.horizontalPadding(context),
                  8,
                  Responsive.horizontalPadding(context),
                  96,
                ),
                children: [
                  if (widget.tabs case final tabs?) ...[
                    tabs,
                    const SizedBox(height: 12),
                  ],
                  if (provider.errorMessage != null)
                    ProviderErrorBanner(
                      message: provider.errorMessage!,
                      onDismiss: provider.clearError,
                    ),
                  if (closed.isEmpty && open.isEmpty)
                    EmptyStateWidget(
                      icon: Icons.point_of_sale_rounded,
                      title: 'No shifts yet',
                      subtitle:
                          'Open a shift with the cash that is in the drawer now. When '
                          'you close, the app tells you how much there should be.',
                      buttonText: canManage ? 'Open shift' : null,
                      onButtonPressed: canManage ? _openShift : null,
                    ),
                  if (closed.isNotEmpty) ...[
                    Row(
                      children: [
                        Expanded(
                          child: MetricCard(
                            label: 'Closed shifts',
                            value: '${closed.length}',
                            icon: Icons.lock_rounded,
                            dense: true,
                            index: 0,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: MetricCard(
                            label: 'Cash was short',
                            value: '$shortfalls',
                            icon: Icons.report_gmailerrorred_rounded,
                            color: shortfalls == 0
                                ? AppTheme.successColor
                                : AppTheme.dangerColor,
                            dense: true,
                            index: 1,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (open.isNotEmpty) ...[
                    const SectionHeader(title: 'Open now', animate: false),
                    for (final session in open)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _OpenShiftCard(session: session, symbol: symbol),
                      ),
                  ],
                  if (closed.isNotEmpty) ...[
                    const SectionHeader(
                      title: 'Earlier shifts',
                      animate: false,
                    ),
                    for (final (i, session) in closed.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AnimatedListItem(
                          index: i,
                          child: _ClosedShiftCard(
                            session: session,
                            symbol: symbol,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
    );
  }

  /// On a computer all shifts stand in one table, so that the counts of a week
  /// can be compared. A shift that is open says nothing of its cash here
  /// either, see [_OpenShiftCard].
  Widget _table(
    RegisterSessionProvider provider,
    List<RegisterSessionModel> open,
    List<RegisterSessionModel> closed,
    int shortfalls,
    String symbol,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.tabs case final tabs?)
          Padding(
            padding: EdgeInsets.fromLTRB(
              Responsive.horizontalPadding(context),
              0,
              Responsive.horizontalPadding(context),
              10,
            ),
            child: tabs,
          ),
        if (provider.errorMessage case final error?)
          ProviderErrorBanner(message: error, onDismiss: provider.clearError),
        Expanded(
          child: Records<RegisterSessionModel>(
            records: [...open, ...closed],
            idOf: (s) => s.id,
            opensFirst: true,
            onOpen: (s) => _openRecord(context, s),
            groupOf: (s) => s.isOpen ? 'Open now' : 'Earlier shifts',
            head: closed.isEmpty
                ? null
                : DeskSums([
                    DeskSum('Closed shifts', '${closed.length}'),
                    DeskSum(
                      'Cash was short',
                      shortfalls == 1 ? '1 time' : '$shortfalls times',
                      color: shortfalls == 0
                          ? AppTheme.success(context)
                          : AppTheme.danger(context),
                    ),
                    DeskSum(
                      'Sales in them',
                      Money.withSymbol(
                        symbol,
                        closed.fold(0.0, (sum, s) => sum + s.salesTotal),
                      ),
                    ),
                  ]),
            card: (context, s) => s.isOpen
                ? _OpenShiftCard(session: s, symbol: symbol)
                : _ClosedShiftCard(session: s, symbol: symbol),
            columns: _columns(symbol),
          ),
        ),
      ],
    );
  }

  static List<RecordColumn<RegisterSessionModel>> _columns(String symbol) => [
    RecordColumn(
      'Counter',
      flex: 3,
      by: (s) => s.registerName.toLowerCase(),
      cell: (context, s) => NameCell(
        s.registerName,
        picture: ToyBlock(
          icon: s.isOpen
              ? Icons.point_of_sale_rounded
              : s.isBalanced
              ? Icons.check_rounded
              : Icons.priority_high_rounded,
          color: s.isOpen
              ? AppTheme.peacock
              : s.isBalanced
              ? AppTheme.leaf
              : AppTheme.rani,
          size: 40,
        ),
        line: Records.roomFor(context, 1100) ? null : s.openedByName,
      ),
    ),
    RecordColumn(
      'Opened by',
      from: 1100,
      by: (s) => s.openedByName.isEmpty ? null : s.openedByName.toLowerCase(),
      cell: (_, s) => TextCell(s.openedByName),
    ),
    RecordColumn(
      'Opened',
      width: 128,
      by: (s) => s.openedAt,
      cell: (_, s) => TextCell(_dayTime(s.openedAt)),
    ),
    RecordColumn(
      'Closed',
      width: 128,
      from: 780,
      by: (s) => s.closedAt,
      cell: (_, s) => TextCell(s.closedAt == null ? '' : _dayTime(s.closedAt!)),
    ),
    RecordColumn(
      'Bills',
      width: 52,
      end: true,
      from: 880,
      by: (s) => s.isOpen ? null : s.invoiceCount,
      cell: (_, s) =>
          FigureCell(s.isOpen ? null : '${s.invoiceCount}', strong: false),
    ),
    RecordColumn(
      'Sales',
      width: 112,
      end: true,
      from: 1000,
      by: (s) => s.isOpen ? null : s.salesTotal,
      cell: (_, s) => FigureCell(
        s.isOpen ? null : Money.withSymbol(symbol, s.salesTotal),
        strong: false,
      ),
    ),
    RecordColumn(
      'At the start',
      width: 112,
      end: true,
      from: 1240,
      by: (s) => s.openingFloat,
      cell: (_, s) =>
          FigureCell(Money.withSymbol(symbol, s.openingFloat), strong: false),
    ),
    RecordColumn(
      'Counted',
      width: 112,
      end: true,
      from: 640,
      by: (s) => s.isOpen ? null : s.countedCash,
      cell: (_, s) =>
          FigureCell(s.isOpen ? null : Money.withSymbol(symbol, s.countedCash)),
    ),
    RecordColumn(
      'Cash',
      width: 128,
      end: true,
      by: (s) => s.isOpen ? null : s.variance,
      cell: (context, s) => s.isOpen
          ? StatusBadge('Open', color: AppTheme.success(context))
          : StatusBadge(
              _cashWords(s, symbol),
              color: s.isBalanced
                  ? AppTheme.success(context)
                  : AppTheme.danger(context),
            ),
    ),
  ];
}

void _openRecord(BuildContext context, RegisterSessionModel session) =>
    openRecord(
      context,
      AppRoutes.registerSessionDetail,
      arguments: session.id,
      id: session.id,
    );

/// Whether the count of a closed shift was right.
String _cashWords(RegisterSessionModel session, String symbol) {
  final off = Money.short(symbol, session.variance.abs());
  return session.isBalanced
      ? 'Cash is right'
      : session.variance > 0
      ? '$off too much'
      : '$off short';
}

String _dayTime(DateTime at) => AppDates.of('d MMM, h:mm a').format(at);

/// A shift that is running. It never says how much cash there should be: who
/// has read that here does not count the drawer any more, and a difference stays
/// hidden. The shift's own page tells it after the count.
class _OpenShiftCard extends StatelessWidget {
  const _OpenShiftCard({required this.session, required this.symbol});

  final RegisterSessionModel session;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final who = session.openedByName;
    return RecordCard(
      onTap: () => _openRecord(context, session),
      leading: const ToyBlock(
        icon: Icons.point_of_sale_rounded,
        color: AppTheme.peacock,
        size: 40,
      ),
      title: session.registerName,
      subtitle:
          '${who.isEmpty ? 'Since' : '$who, since'} '
          '${_dayTime(session.openedAt)}',
      badges: [StatusBadge('Open', color: AppTheme.success(context))],
      amount: Money.withSymbol(symbol, session.openingFloat),
      note: 'at the start',
    );
  }
}

class _ClosedShiftCard extends StatelessWidget {
  const _ClosedShiftCard({required this.session, required this.symbol});

  final RegisterSessionModel session;
  final String symbol;

  String get _when {
    final from = session.openedAt;
    final to = session.closedAt;
    if (to == null) return _dayTime(from);
    return DateUtils.isSameDay(from, to)
        ? '${_dayTime(from)} to ${AppDates.time.format(to)}'
        : '${_dayTime(from)} to ${_dayTime(to)}';
  }

  @override
  Widget build(BuildContext context) {
    final sales = session.invoiceCount;
    final right = session.isBalanced;
    return RecordCard(
      onTap: () => _openRecord(context, session),
      leading: ToyBlock(
        icon: right ? Icons.check_rounded : Icons.priority_high_rounded,
        color: right ? AppTheme.leaf : AppTheme.rani,
        size: 40,
      ),
      title: session.registerName,
      subtitle: '$_when, ${sales == 1 ? '1 sale' : '$sales sales'}',
      amount: Money.withSymbol(symbol, session.countedCash),
      note: _cashWords(session, symbol),
      noteColor: right ? AppTheme.success(context) : AppTheme.danger(context),
    );
  }
}
