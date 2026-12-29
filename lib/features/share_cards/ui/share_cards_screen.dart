import 'package:flutter/material.dart';

import '../../../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/features/share_cards/models/share_card_model.dart';
import 'package:ibad_al_rahmann/features/share_cards/services/share_cards_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:shimmer/shimmer.dart';
import 'package:share_plus/share_plus.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ibad_al_rahmann/core/helpers/background_resource_download_service.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class ShareCardsScreen extends StatefulWidget {
  const ShareCardsScreen({super.key});

  @override
  State<ShareCardsScreen> createState() => _ShareCardsScreenState();
}

class _ShareCardsScreenState extends State<ShareCardsScreen> {
  final ShareCardsService _service = ShareCardsService();
  List<ShareCardCategory> _categories = [];
  bool _isLoading = true;
  int _selectedCategoryIndex = 0;
  final Set<String> _downloadingUrls = {};

  void _onCatalogChanged() {
    if (!mounted) return;
    setState(() {
      _categories = ShareCardsService.categoriesNotifier.value;
      if (_categories.isNotEmpty) _isLoading = false;
      if (_selectedCategoryIndex >= _categories.length) {
        _selectedCategoryIndex = 0;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    ShareCardsService.loadCachedShareCards();
    _categories = ShareCardsService.categoriesNotifier.value;
    _isLoading = _categories.isEmpty;
    ShareCardsService.categoriesNotifier.addListener(_onCatalogChanged);
    _loadData();
  }

  @override
  void dispose() {
    ShareCardsService.categoriesNotifier.removeListener(_onCatalogChanged);
    super.dispose();
  }

  Future<void> _loadData() async {
    final data = await _service.fetchShareCards();
    if (mounted) {
      setState(() {
        _categories = data;
        _isLoading = false;
      });
    }
  }

  Future<void> _downloadAndShare(String url) async {
    setState(() => _downloadingUrls.add(url));
    try {
      final tempDir = await getTemporaryDirectory();
      final path = '${tempDir.path}/share_image_${url.hashCode}.jpg';
      await BackgroundResourceDownloadService.instance.downloadToPath(
        id: 'share-card:share:${url.hashCode}',
        url: url,
        destinationPath: path,
        displayName: 'صورة للمشاركة',
      );
      if (mounted) {
        GoldToast.show(context, 'تم تجهيز الصورة للمشاركة');
      }
      await SharePlus.instance.share(
        ShareParams(files: [XFile(path)], text: 'من تطبيق عباد الرحمن'),
      );
    } catch (e) {
      if (mounted) {
        GoldToast.show(
          context,
          'فشل في مشاركة الصورة',
          variant: GoldPopupVariant.error,
        );
      }
    } finally {
      if (mounted) setState(() => _downloadingUrls.remove(url));
    }
  }

  Future<void> _saveToGallery(String url) async {
    setState(() => _downloadingUrls.add(url));
    try {
      final tempDir = await getTemporaryDirectory();
      final path = '${tempDir.path}/temp_save_${url.hashCode}.jpg';
      await BackgroundResourceDownloadService.instance.downloadToPath(
        id: 'share-card:gallery:${url.hashCode}',
        url: url,
        destinationPath: path,
        displayName: 'صورة للحفظ',
      );
      if (!await Gal.hasAccess(toAlbum: true)) {
        await Gal.requestAccess(toAlbum: true);
      }
      await Gal.putImage(path);
      if (mounted) {
        GoldToast.show(context, 'تم حفظ الصورة في المعرض بنجاح');
      }
    } catch (e) {
      if (mounted) {
        GoldToast.show(
          context,
          'فشل في حفظ الصورة',
          variant: GoldPopupVariant.error,
        );
      }
    } finally {
      if (mounted) setState(() => _downloadingUrls.remove(url));
    }
  }

  void _showFullScreenImage(String url) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: AppTokens.transparent,
        insetPadding: EdgeInsets.zero,
        child: Stack(
          alignment: Alignment.center,
          children: [
            InteractiveViewer(
              child: CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.contain,
                placeholder: (context, url) => CircularProgressIndicator(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldBright
                      : AppTokens.goldOnLight,
                ),
              ),
            ),
            PositionedDirectional(
              top: 40.h,
              end: 20.w,
              child: IconButton(
                tooltip: 'إغلاق',
                style: IconButton.styleFrom(
                  backgroundColor: AppTokens.black,
                  foregroundColor: context.goldText,
                  side: const BorderSide(
                    color: AppTokens.goldBright,
                    width: 1.5,
                  ),
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.close, size: 26),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = isDark ? AppTokens.goldBright : AppTokens.goldOnLight;

    return Scaffold(
      backgroundColor: isDark ? AppTokens.black : AppTokens.creamLight,
      appBar: AppBar(
        title: Text(
          "بطاقات المشاركة",
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: gold,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        backgroundColor: isDark ? AppTokens.black : AppTokens.creamLight,
        elevation: 0,
        iconTheme: IconThemeData(color: gold),
      ),
      body: _isLoading
          ? _buildLoadingState()
          : _categories.isEmpty
          ? _buildEmptyState()
          : Column(
              children: [
                _buildCategoryTabs(),
                Expanded(child: _buildCardsGrid()),
              ],
            ),
    );
  }

  Widget _buildCategoryTabs() {
    return Container(
      height: 50.h,
      padding: EdgeInsets.symmetric(vertical: 8.h),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        reverse: true,
        itemCount: _categories.length,
        itemBuilder: (context, index) {
          final isSelected = _selectedCategoryIndex == index;
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: 8.w),
            child: MetallicChip(
              selected: isSelected,
              onSelected: (_) => setState(() => _selectedCategoryIndex = index),
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 4.h),
              label: Text(
                _categories[index].categoryName,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 12.sp,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCardsGrid() {
    final items = _categories[_selectedCategoryIndex].items;
    return GridView.builder(
      padding: EdgeInsets.all(16.w),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12.w,
        mainAxisSpacing: 12.h,
        childAspectRatio: 0.8,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final fullUrl = _service.getFullImageUrl(item.url);
        return _buildCardItem(item, fullUrl);
      },
    );
  }

  Widget _buildCardItem(ShareCardItem item, String url) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = isDark ? AppTokens.goldBright : AppTokens.goldOnLight;

    final isDownloading = _downloadingUrls.contains(url);
    return GoldCard(
      borderRadius: BorderRadius.circular(12.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => _showFullScreenImage(url),
              child: ClipRRect(
                borderRadius: BorderRadius.vertical(top: Radius.circular(12.r)),
                child: CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  memCacheWidth: 400, // Optimize memory usage for grid images
                  placeholder: (context, url) => Shimmer.fromColors(
                    baseColor: isDark
                        ? AppTokens.darkSurfaceWarm
                        : AppTokens.goldContainerLight,
                    highlightColor: isDark
                        ? AppTokens.darkCardWarm
                        : AppTokens.creamLight,
                    child: Container(
                      color: isDark ? AppTokens.black : AppTokens.creamLight,
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.image_outlined,
                        color: gold,
                        size: 32.sp,
                      ),
                    ),
                  ),
                  errorWidget: (context, url, error) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.broken_image_outlined,
                          color: gold,
                          size: 32.sp,
                        ),
                        SizedBox(height: 6.h),
                        Text(
                          'تعذر تحميل الصورة',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11.sp,
                            fontWeight: FontWeight.bold,
                            color: gold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(8.w),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                isDownloading
                    ? SizedBox(
                        width: 20.w,
                        height: 20.w,
                        child: CircularProgressIndicator(
                          color: gold,
                          strokeWidth: 2,
                        ),
                      )
                    : TextButton.icon(
                        onPressed: () => _downloadAndShare(url),
                        style: TextButton.styleFrom(
                          foregroundColor: gold,
                          minimumSize: const Size(72, 48),
                          alignment: Alignment.center,
                        ),
                        icon: Icon(Icons.share_outlined, color: gold, size: 22),
                        label: const Text(
                          'مشاركة',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                isDownloading
                    ? SizedBox(
                        width: 20.w,
                        height: 20.w,
                        child: CircularProgressIndicator(
                          color: gold,
                          strokeWidth: 2,
                        ),
                      )
                    : TextButton.icon(
                        onPressed: () => _saveToGallery(url),
                        style: TextButton.styleFrom(
                          foregroundColor: gold,
                          minimumSize: const Size(72, 48),
                          alignment: Alignment.center,
                        ),
                        icon: Icon(
                          Icons.save_alt_rounded,
                          color: gold,
                          size: 22,
                        ),
                        label: const Text(
                          'حفظ',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingState() {
    return Center(
      child: CircularProgressIndicator(
        color: (Theme.of(context).brightness == Brightness.dark
            ? AppTokens.goldBright
            : AppTokens.goldOnLight),
        strokeWidth: 3.w,
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.image_not_supported_outlined,
            size: 64.sp,
            color: (Theme.of(context).brightness == Brightness.dark
                ? AppTokens.goldCream
                : AppTokens.goldOnLight),
          ),
          SizedBox(height: 16.h),
          Text(
            "لا توجد بطاقات متاحة حالياً",
            style: TextStyle(
              fontFamily: 'Cairo',
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldCream
                  : AppTokens.goldOnLight),
            ),
          ),
        ],
      ),
    );
  }
}
