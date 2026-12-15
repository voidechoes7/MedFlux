import 'package:qynx_qbank/src/presentation/block_difficulty.dart';
import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/clinical_reference.dart';

class BoardFeedback extends StatelessWidget {
  const BoardFeedback({required this.accountId, required this.itemId, super.key});
  final String accountId;
  final Object? itemId;

  @override
  Widget build(BuildContext context) => FutureBuilder<BoardLibrary?>(
    future: BoardLibrary.load(accountId),
    builder: (context, snapshot) {
      final item = snapshot.data?.forItem(itemId);
      if (item == null || (item.percentage == null && item.level == null)) {
        return const SizedBox.shrink();
      }
      return Padding(padding: const EdgeInsets.only(top: 14),
        child: PeerSummary(item: item));
    },
  );
}

