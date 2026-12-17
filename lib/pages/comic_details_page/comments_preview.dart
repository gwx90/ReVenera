part of 'comic_page.dart';

class _CommentsPart extends StatefulWidget {
  const _CommentsPart({required this.comments, required this.showMore});

  final List<Comment> comments;
  final VoidCallback? showMore;

  @override
  State<_CommentsPart> createState() => _CommentsPartState();
}

class _CommentsPartState extends State<_CommentsPart> {
  final scrollController = ScrollController();

  @override
  void dispose() {
    scrollController.dispose();
    super.dispose();
  }

  void _move(double delta) {
    final target = (scrollController.offset + delta).clamp(
      0.0,
      scrollController.position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      scrollController.jumpTo(target);
    } else {
      scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final comments = widget.comments
        .where((c) => !_shouldBlockComment(c))
        .toList();
    if (comments.isEmpty) return const SliverToBoxAdapter();
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final labels = MaterialLocalizations.of(context);
    return SliverToBoxAdapter(
      child: LayoutBuilder(
        builder: (context, box) {
          final width = math.min(
            352.0,
            box.maxWidth - (comments.length > 1 ? 24 : 0),
          );
          final overflow = comments.length * (width + 8) - 8 > box.maxWidth;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SectionHeading(
                'Comments'.tl,
                Icons.forum_outlined,
                trailing: overflow
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: labels.previousPageTooltip,
                            icon: const Icon(Icons.chevron_left_rounded),
                            onPressed: () => _move(-width - 8),
                          ),
                          IconButton(
                            tooltip: labels.nextPageTooltip,
                            icon: const Icon(Icons.chevron_right_rounded),
                            onPressed: () => _move(width + 8),
                          ),
                        ],
                      )
                    : null,
              ),
              SizedBox(
                height: 72 + 108 * scale,
                child: ListView.separated(
                  controller: scrollController,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.zero,
                  itemCount: comments.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) => SizedBox(
                    width: width,
                    child: _CommentWidget(comment: comments[index]),
                  ),
                ),
              ),
              if (widget.showMore != null)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: PressFeedback(
                    child: TextButton.icon(
                      onPressed: widget.showMore,
                      label: Text('View more'.tl),
                      icon: const Icon(Icons.arrow_forward_rounded),
                      iconAlignment: IconAlignment.end,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _CommentWidget extends StatelessWidget {
  const _CommentWidget({required this.comment});

  final Comment comment;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final type = Theme.of(context).textTheme;
    final placeholder = Icon(
      Icons.person_rounded,
      color: colors.onSecondaryContainer,
    );
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipOval(
                child: Container(
                  width: 36,
                  height: 36,
                  color: colors.secondaryContainer,
                  child: comment.avatar?.trim().isNotEmpty == true
                      ? Image(
                          image: CachedImageProvider(comment.avatar!),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => placeholder,
                        )
                      : placeholder,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  comment.userName,
                  style: type.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: RichCommentContent(text: comment.content, showImages: false),
          ),
          if (comment.time != null) ...[
            const SizedBox(height: 6),
            Text(
              comment.time!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}
