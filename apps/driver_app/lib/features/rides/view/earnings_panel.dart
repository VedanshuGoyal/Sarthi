import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sarthi_shared/sarthi_shared.dart';

import '../../../l10n/l10n.dart';
import '../domain/payout.dart';
import '../domain/ride.dart';
import '../rides_providers.dart';
import 'ride_detail_screen.dart';
import 'ride_format.dart';
import 'ride_labels.dart';
import 'widgets/ride_widgets.dart';

/// The Earnings tab: today's total up top, the week / month / all-time
/// windows, where the money stands (customers yet to pay, due to the driver,
/// paid to their bank), the payouts Mātali has made, and the completed trips
/// that make them up.
///
/// The windows are trip fares as booked — what the trips were worth — with
/// the driver's share of them beside, when the server sends it. The money
/// card is the balance: customers pay Mātali by UPI, and Mātali pays the
/// driver's share (after its commission) to their bank.
class EarningsPanel extends ConsumerWidget {
  const EarningsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.watch(earningsViewModelProvider);
    final rides = ref.watch(myRidesViewModelProvider);
    final e = vm.earnings;
    final t = SkylineTokens.of(context);
    final l10n = context.l10n;
    final recent = rides.completed.take(20).toList();

    return Scaffold(
      appBar: AppBar(title: Text(l10n.earningsTitle)),
      body: RefreshIndicator(
        onRefresh: () => Future.wait([vm.load(), rides.load()]),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            Skyline.s20,
            Skyline.s8,
            Skyline.s20,
            Skyline.s32,
          ),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _TodayHero(period: e.today, loading: !vm.hasLoaded),
                    if (vm.hasLoaded) ...[
                      const SizedBox(height: Skyline.s8),
                      Text(
                        RideFormat.driverRating(e.rating),
                        style: t.body(size: 13),
                      ),
                    ],
                    if (vm.error != null) ...[
                      const SizedBox(height: Skyline.s12),
                      Text(vm.error!, style: t.body(size: 13, color: t.danger)),
                    ],
                    const SizedBox(height: Skyline.s16),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final tiles = [
                          _PeriodTile(
                            label: l10n.earningsThisWeek,
                            period: e.week,
                          ),
                          _PeriodTile(
                            label: l10n.earningsThisMonth,
                            period: e.month,
                          ),
                          _PeriodTile(
                            label: l10n.earningsAllTime,
                            period: e.total,
                          ),
                        ];
                        // Three across when there's room, else a 2 + 1 grid.
                        if (constraints.maxWidth >= 480) {
                          return Row(
                            children: [
                              for (final (i, tile) in tiles.indexed) ...[
                                if (i > 0) const SizedBox(width: Skyline.s12),
                                Expanded(child: tile),
                              ],
                            ],
                          );
                        }
                        return Column(
                          children: [
                            Row(
                              children: [
                                Expanded(child: tiles[0]),
                                const SizedBox(width: Skyline.s12),
                                Expanded(child: tiles[1]),
                              ],
                            ),
                            const SizedBox(height: Skyline.s12),
                            SizedBox(width: double.infinity, child: tiles[2]),
                          ],
                        );
                      },
                    ),
                    if (vm.hasLoaded) ...[
                      const SizedBox(height: Skyline.s16),
                      _MoneyCard(payments: e.payments),
                    ],
                    if (vm.payoutsLoaded) ...[
                      const SizedBox(height: Skyline.s24),
                      SectionHeader(title: l10n.earningsPayoutsHeader),
                      _PayoutsList(payouts: vm.payouts),
                    ],
                    const SizedBox(height: Skyline.s24),
                    SectionHeader(title: l10n.earningsCompletedTrips),
                    if (recent.isEmpty)
                      PanelMessage(
                        icon: Icons.receipt_long_rounded,
                        title: l10n.earningsNoTripsTitle,
                        body: l10n.earningsNoTripsBody,
                      )
                    else
                      SkylineCard(
                        padding: const EdgeInsets.symmetric(
                          vertical: Skyline.s8,
                        ),
                        // The rows are tappable: their ink needs a
                        // Material above the card's fill, not under it.
                        child: Material(
                          type: MaterialType.transparency,
                          child: Column(
                            children: [
                              for (final (i, ride) in recent.indexed) ...[
                                if (i > 0)
                                  const Divider(
                                    indent: Skyline.s16,
                                    endIndent: Skyline.s16,
                                  ),
                                _TripRow(ride: ride),
                              ],
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodayHero extends StatelessWidget {
  const _TodayHero({required this.period, required this.loading});

  final EarningsPeriod period;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final t = SkylineTokens.of(context);
    final l10n = context.l10n;
    final muted = t.onPrimary.withValues(alpha: 0.75);
    return Container(
      padding: const EdgeInsets.all(Skyline.s24),
      decoration: BoxDecoration(
        color: t.primary,
        borderRadius: BorderRadius.circular(Skyline.radiusLg),
        boxShadow: t.primaryGlow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.earningsToday, style: t.label(size: 14, color: muted)),
          const SizedBox(height: Skyline.s8),
          Text(
            loading ? '—' : RideFormat.rupees(period.rupees),
            style: t.figure(40, color: t.onPrimary),
          ),
          const SizedBox(height: Skyline.s8),
          Text(
            l10n.earningsTripsCompleted(period.rides),
            style: t.body(size: 14, color: muted),
          ),
          if (!loading && period.netRupees != null) ...[
            const SizedBox(height: 2),
            Text(
              l10n.earningsYoursAfterCommission(
                RideFormat.rupees(period.netRupees!),
              ),
              style: t.body(size: 14, color: muted),
            ),
          ],
        ],
      ),
    );
  }
}

class _PeriodTile extends StatelessWidget {
  const _PeriodTile({required this.label, required this.period});

  final String label;
  final EarningsPeriod period;

  @override
  Widget build(BuildContext context) {
    final t = SkylineTokens.of(context);
    final l10n = context.l10n;
    return SkylineCard(
      padding: const EdgeInsets.all(Skyline.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.label(size: 12.5)),
          const SizedBox(height: Skyline.s8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(RideFormat.rupees(period.rupees), style: t.figure(22)),
          ),
          const SizedBox(height: 2),
          Text(l10n.earningsTrips(period.rides), style: t.body(size: 12.5)),
          if (period.netRupees case final net?)
            Text(
              l10n.earningsYours(RideFormat.rupees(net)),
              style: t.label(size: 12.5, color: t.success),
            ),
        ],
      ),
    );
  }
}

/// Where the driver's money is: yet to be paid by customers, due to them
/// from Mātali, and already in their bank.
class _MoneyCard extends StatelessWidget {
  const _MoneyCard({required this.payments});

  final DriverPayments payments;

  @override
  Widget build(BuildContext context) {
    final t = SkylineTokens.of(context);
    final l10n = context.l10n;
    final p = payments;
    final lastPayout = p.lastPayoutAt;
    final rows = [
      (
        Icons.hourglass_top_rounded,
        l10n.earningsAwaitingCustomers,
        l10n.earningsTrips(p.awaitingCustomerRides),
        p.awaitingCustomerPaise,
      ),
      (
        Icons.account_balance_wallet_rounded,
        l10n.earningsDueToYou,
        l10n.earningsDueDetail(p.dueRides),
        p.duePaise,
      ),
      (
        Icons.check_circle_rounded,
        l10n.earningsPaidToBank,
        lastPayout == null
            ? l10n.earningsNoPayoutsYet
            : l10n.earningsLastPayout(RideFormat.when(lastPayout)),
        p.paidOutPaise,
      ),
    ];
    return SkylineCard(
      padding: const EdgeInsets.symmetric(vertical: Skyline.s8),
      child: Column(
        children: [
          for (final (i, (icon, label, detail, paise)) in rows.indexed) ...[
            if (i > 0)
              const Divider(indent: Skyline.s16, endIndent: Skyline.s16),
            ListTile(
              leading: Icon(icon, color: t.primaryText),
              title: Text(label),
              subtitle: Text(detail),
              trailing: Text(
                RideFormat.rupees((paise / 100).round()),
                style: t.figure(16),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The bank transfers Mātali has made to the driver, newest first, each with
/// the reference to find it on a bank statement.
class _PayoutsList extends StatelessWidget {
  const _PayoutsList({required this.payouts});

  final List<Payout> payouts;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (payouts.isEmpty) {
      return PanelMessage(
        icon: Icons.account_balance_rounded,
        title: l10n.earningsNoPayoutsYet,
        body: l10n.earningsNoPayoutsBody,
      );
    }
    final t = SkylineTokens.of(context);
    return SkylineCard(
      padding: const EdgeInsets.symmetric(vertical: Skyline.s8),
      child: Column(
        children: [
          for (final (i, payout) in payouts.indexed) ...[
            if (i > 0)
              const Divider(indent: Skyline.s16, endIndent: Skyline.s16),
            ListTile(
              leading: Icon(Icons.check_circle_rounded, color: t.success),
              title: Text(
                l10n.earningsPayoutTitle(
                  payout.rides,
                  RideFormat.when(payout.createdAt),
                ),
              ),
              subtitle: payout.reference.isEmpty
                  ? null
                  : Text(
                      l10n.earningsPayoutReference(payout.reference),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              trailing: Text(
                RideFormat.rupees(payout.rupees),
                style: t.figure(16),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TripRow extends StatelessWidget {
  const _TripRow({required this.ride});

  final Ride ride;

  @override
  Widget build(BuildContext context) {
    final t = SkylineTokens.of(context);
    final l10n = context.l10n;
    final at = ride.completedAt ?? ride.scheduledAt;
    return ListTile(
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => RideDetailScreen(ride: ride))),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: t.primarySoft,
          borderRadius: BorderRadius.circular(Skyline.radiusSm),
        ),
        child: Icon(tripKindIcon(ride.kind), size: 20, color: t.primaryText),
      ),
      title: Text(
        ride.pickup.shortName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          ride.kind.labelIn(l10n),
          RideFormat.when(at),
          if (ride.paymentStatus != RidePaymentStatus.none)
            ride.paymentStatus.labelIn(l10n),
        ].join(' · '),
      ),
      trailing: Text(RideFormat.rupees(ride.fareRupees), style: t.figure(16)),
    );
  }
}
