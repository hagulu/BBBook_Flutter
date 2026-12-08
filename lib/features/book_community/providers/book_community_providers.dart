import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_providers.dart';
import '../data/book_community_api.dart';
import '../models/book_community.dart';

final bookCommunityApiProvider = Provider<BookCommunityApi>((ref) {
  return BookCommunityApi(apiClient: ref.watch(apiClientProvider));
});

/// isbn13 기준 커뮤니티 미리보기(최근 독자평·평균 별점·독후감/토론 개수).
final bookCommunityPreviewProvider = FutureProvider.autoDispose
    .family<BookCommunityPreview, String>((ref, isbn13) {
      return ref.watch(bookCommunityApiProvider).getPreview(isbn13);
    });
