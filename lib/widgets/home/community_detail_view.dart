import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../models/community_post.dart';
import '../../services/account_repository.dart';
import '../../services/supabase/supabase_account_repository.dart';
import 'discover_communities_view.dart';
import 'create_post_view.dart';
import 'post_comments_view.dart';
import 'video_post_player.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../screens/home/chatpage.dart';
import '../../services/chat_service.dart';
import '../../models/chat_models.dart';

class CommunityDetailView extends StatefulWidget {
  final CommunityModel community;
  final VoidCallback onBack;
  final VoidCallback? onCommunityJoinedChanged;

  const CommunityDetailView({
    super.key,
    required this.community,
    required this.onBack,
    this.onCommunityJoinedChanged,
  });

  @override
  State<CommunityDetailView> createState() => _CommunityDetailViewState();
}

class _CommunityDetailViewState extends State<CommunityDetailView> {
  late bool _isJoined;
  String? _chatRoomId;
  bool _isChatParticipant = false;
  bool _isLoadingChat = false;
  String _selectedTab = 'Hot'; // 'Hot', 'New', 'Top'
  String _notificationSetting = 'Popular posts'; // 'Mute', 'All new posts', 'Popular posts', 'Off'
  bool _isMuted = false;
  bool _isLoadingPosts = false;
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  List<CommunityPost> _posts = [];

  @override
  void initState() {
    super.initState();
    _isJoined = widget.community.isJoined;
    _loadPosts();
    _checkChatStatus();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _checkChatStatus() async {
    if (!mounted) return;
    setState(() => _isLoadingChat = true);
    try {
      final repo = context.read<AccountRepository>();
      final roomId = await repo.getCommunityChatRoomId(widget.community.id);
      
      if (mounted) {
        setState(() {
          _chatRoomId = roomId;
          if (_chatRoomId != null) {
            _isChatParticipant = ChatService().chatRooms.any((room) => room.id == _chatRoomId);
          }
        });
      }
    } catch (e) {
      debugPrint('Error checking chat status: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoadingChat = false);
      }
    }
  }

  Future<void> _openCommunityChat() async {
    if (!mounted) return;
    if (_chatRoomId == null) {
      if (!mounted) return;
      // Try to fetch it again if it was null
      final repo = context.read<AccountRepository>();
      final roomId = await repo.getCommunityChatRoomId(widget.community.id);
      if (mounted) {
        setState(() => _chatRoomId = roomId);
      }
    }

    if (_chatRoomId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This community doesn\'t have a chat room yet.')),
        );
      }
      return;
    }

    if (!_isChatParticipant) {
      setState(() => _isLoadingChat = true);
      try {
        if (!mounted) return;
        final repo = context.read<AccountRepository>();
        
        // Ensure community membership first (redundant check but safe)
        if (!_isJoined) {
          await repo.joinCommunity(widget.community.id);
          setState(() {
            _isJoined = true;
            widget.community.isJoined = true;
          });
          widget.onCommunityJoinedChanged?.call();
        }
        
        // Join the chat
        await repo.joinCommunityChat(widget.community.id);
        
        // Update local state and refresh chat rooms in service
        if (!mounted) return;
        _isChatParticipant = true;
        await ChatService().refreshChatRooms();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to join chat: ${e.toString()}')),
          );
        }
        return;
      } finally {
        if (mounted) {
          setState(() => _isLoadingChat = false);
        }
      }
    }

    if (!mounted) return;

    // Navigate to ChatPage
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ChatPage(
          roomId: _chatRoomId!,
          roomName: widget.community.name,
          isGroup: true,
          communityId: widget.community.id,
          otherParticipant: ChatParticipant(
            id: 'community_${widget.community.id}',
            username: widget.community.name,
          ),
        ),
      ),
    );
  }

  List<CommunityPost> get _filteredPosts {
    if (_searchQuery.isEmpty) return _posts;
    final query = _searchQuery.toLowerCase().trim();
    return _posts.where((post) {
      final titleMatch = post.title.toLowerCase().contains(query);
      final bodyMatch = post.bodyText?.toLowerCase().contains(query) ?? false;
      return titleMatch || bodyMatch;
    }).toList();
  }

  Future<void> _loadPosts() async {
    setState(() => _isLoadingPosts = true);
    try {
      if (!mounted) return;
      final repo = context.read<AccountRepository>();
      final posts = await repo.fetchCommunityPosts(communityId: widget.community.id);
      if (mounted) {
        setState(() {
          _posts = posts;
          _isLoadingPosts = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingPosts = false);
      }
    }
  }

  void _toggleJoin() async {
    if (_isJoined) {
      // Logic for leaving
      final originalJoined = _isJoined;
      setState(() {
        _isJoined = false;
        widget.community.isJoined = false;
      });

      try {
        final repo = context.read<AccountRepository>();
        await repo.leaveCommunity(widget.community.id);
        
        // Ensure chat rooms are refreshed in the service to reflect the departure
        if (mounted) {
          await ChatService().refreshChatRooms();
          setState(() {
            _isChatParticipant = false;
          });
        }

        widget.onCommunityJoinedChanged?.call();
        if (mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Left ${widget.community.name}')),
          );
        }
      } catch (e) {
        setState(() {
          _isJoined = originalJoined;
          widget.community.isJoined = _isJoined;
        });
      }
      return;
    }

    // Joining logic with access rules
    final type = widget.community.type.toLowerCase();
    
    if (type == 'restricted' || type == 'private') {
      _showAccessRequestDialog(type);
      return;
    }

    // Public community - join directly
    final originalJoined = _isJoined;
    setState(() {
      _isJoined = true;
      widget.community.isJoined = true;
    });

    try {
      final repo = context.read<AccountRepository>();
      await repo.joinCommunity(widget.community.id);
      widget.onCommunityJoinedChanged?.call();
      
      // Auto-check chat status after joining
      await _checkChatStatus();
    } catch (e) {
      setState(() {
        _isJoined = originalJoined;
        widget.community.isJoined = _isJoined;
      });
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isJoined
              ? 'Joined ${widget.community.name}'
              : 'Left ${widget.community.name}',
          style: GoogleFonts.inter(fontWeight: FontWeight.w600),
        ),
        backgroundColor:
            _isJoined ? const Color(0xFF184938) : const Color(0xFF5E7065),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  void _showAccessRequestDialog(String type) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(type == 'private' ? 'Private Community' : 'Restricted Community'),
        content: Text(
          type == 'private' 
            ? 'Only approved members can view and join this community.' 
            : 'Anyone can see this community, but only approved members can post or join the chat.'
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              if (!mounted) return;
              try {
                final repo = context.read<AccountRepository>();
                await repo.requestCommunityAccess(widget.community.id);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Request sent to community moderators.')),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Failed to send request: ${e.toString()}')),
                  );
                }
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF184938)),
            child: const Text('Request Access'),
          ),
        ],
      ),
    );
  }

  IconData get _notificationBellIcon {
    if (_isMuted || _notificationSetting == 'Off') {
      return Icons.notifications_off_outlined;
    }
    if (_notificationSetting == 'All new posts') {
      return Icons.notifications_active_outlined;
    }
    return Icons.notifications_outlined;
  }

  void _showNotificationSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.0)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 20.0,
                vertical: 16.0,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Drag indicator
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE4ECE5),
                        borderRadius: BorderRadius.circular(2.0),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16.0),

                  // Header
                  Text(
                    'Notifications',
                    style: GoogleFonts.manrope(
                      fontSize: 18.0,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF152C22),
                    ),
                  ),
                  const SizedBox(height: 2.0),
                  Text(
                    widget.community.name,
                    style: GoogleFonts.inter(
                      fontSize: 12.0,
                      color: const Color(0xFF75877C),
                    ),
                  ),
                  const SizedBox(height: 16.0),

                  // Mute toggle option
                  Container(
                    padding: const EdgeInsets.all(12.0),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAFCFA),
                      borderRadius: BorderRadius.circular(14.0),
                      border: Border.all(color: const Color(0xFFE5EBE6)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.volume_off_outlined,
                          color: Color(0xFF152C22),
                          size: 22,
                        ),
                        const SizedBox(width: 14.0),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Mute',
                                style: GoogleFonts.manrope(
                                  fontSize: 14.0,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF152C22),
                                ),
                              ),
                              const SizedBox(height: 1.0),
                              Text(
                                'Hide everything from this community',
                                style: GoogleFonts.inter(
                                  fontSize: 11.0,
                                  color: const Color(0xFF75877C),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: _isMuted,
                          activeThumbColor: const Color(0xFF184938),
                          onChanged: (val) {
                            setSheetState(() {
                              _isMuted = val;
                              if (val) {
                                _notificationSetting = 'Off';
                              } else {
                                _notificationSetting = 'Popular posts';
                              }
                            });
                            setState(() {});
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16.0),

                  // Notification Choices
                  _buildNotificationChoice(
                    title: 'All new posts',
                    subtitle: 'Get notified whenever someone posts',
                    icon: Icons.notifications_outlined,
                    keyName: 'All new posts',
                    setSheetState: setSheetState,
                  ),
                  _buildNotificationChoice(
                    title: 'Popular posts',
                    subtitle: 'Only the highlights from this community',
                    icon: Icons.notifications_active_outlined,
                    keyName: 'Popular posts',
                    setSheetState: setSheetState,
                  ),
                  _buildNotificationChoice(
                    title: 'Off',
                    subtitle: 'No notifications from this community',
                    icon: Icons.notifications_off_outlined,
                    keyName: 'Off',
                    setSheetState: setSheetState,
                  ),
                  const SizedBox(height: 12.0),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildNotificationChoice({
    required String title,
    required String subtitle,
    required IconData icon,
    required String keyName,
    required StateSetter setSheetState,
  }) {
    final bool isSelected = _notificationSetting == keyName;

    return ListTile(
      onTap: () {
        setSheetState(() {
          _notificationSetting = keyName;
          if (keyName == 'Off') {
            _isMuted = true;
          } else {
            _isMuted = false;
          }
        });
        setState(() {});
        Navigator.pop(context);
      },
      contentPadding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
      leading: Icon(
        icon,
        color: isSelected ? const Color(0xFF184938) : const Color(0xFF5E7065),
        size: 22,
      ),
      title: Text(
        title,
        style: GoogleFonts.manrope(
          fontSize: 14.0,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
          color: const Color(0xFF152C22),
        ),
      ),
      subtitle: Text(
        subtitle,
        style: GoogleFonts.inter(
          fontSize: 11.0,
          color: const Color(0xFF75877C),
        ),
      ),
      trailing: isSelected
          ? const Icon(
              Icons.check_rounded,
              color: Color(0xFF184938),
              size: 20,
            )
          : null,
    );
  }

  void _toggleUpvote(CommunityPost post) async {
    final originalState = post.isUpvoted;
    final originalUpvotes = post.upvotes;
    setState(() {
      if (post.isUpvoted) {
        post.isUpvoted = false;
        post.upvotes--;
      } else {
        post.isUpvoted = true;
        post.upvotes++;
      }
    });

    try {
      final repo = context.read<AccountRepository>();
      await repo.toggleUpvote(post.id);
    } catch (e) {
      if (mounted) {
        setState(() {
          post.isUpvoted = originalState;
          post.upvotes = originalUpvotes;
        });
      }
    }
  }

  void _openPostComments(CommunityPost post) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => PostCommentsView(
          postId: post.id,
          communityId: post.communityId,
          communityName: widget.community.name,
          authorUsername: post.authorUsername,
          author: post.authorName,
          timeAgo: timeago.format(post.createdAt, locale: 'en_short'),
          title: post.title,
          bodyText: post.bodyText,
          imageUrl: post.imageUrl,
          postType: post.postType,
          linkUrl: post.linkUrl,
          pollOptions: post.pollOptions,
          pollResults: post.pollResults,
          userPollVote: post.userPollVote,
          initialUpvotes: post.upvotes,
          initialIsUpvoted: post.isUpvoted,
          initialCommentsCount: post.commentsCount,
          onBack: () => Navigator.of(context).pop(),
        ),
      ),
    ).then((_) => _loadPosts());
  }

  void _showCreatePostSheet() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => CreatePostView(
          initialCommunity: widget.community,
          onClose: () => Navigator.of(context).pop(),
          onPostCreated: (postData) async {
            Navigator.of(context).pop();

            try {
              if (!mounted) return;
              final repo = context.read<AccountRepository>();
              await repo.createPost(
                communityId: widget.community.id,
                title: postData['title'],
                bodyText: postData['bodyText'],
                imagePath: postData['imagePath'],
                postType: postData['postType'] ?? 'text',
                linkUrl: postData['linkUrl'],
                pollOptions: postData['pollOptions'],
              );
              _loadPosts();
              
              if (!mounted) return;
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Post published to ${postData['communityName']}!',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                  ),
                  backgroundColor: const Color(0xFF184938),
                  behavior: SnackBarBehavior.floating,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              );
            } catch (e) {
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Failed to publish post: ${e.toString()}'),
                  backgroundColor: Colors.redAccent,
                ),
              );
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F9F6),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Banner with Action Controls Overlay
            Stack(
              clipBehavior: Clip.none,
              children: [
                // Banner Image / Background
                Container(
                  height: 150.0,
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    color: Color(0xFF184938),
                  ),
                  child: Image.asset(
                    'assets/banner/Banner.png',
                    width: double.infinity,
                    height: 150.0,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) {
                      return Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFF184938), Color(0xFF2E6B52)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.directions_bike_rounded,
                            size: 60,
                            color: Color(0x33FFFFFF),
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // Top Floating Action Buttons (Back, Search, Options)
                Positioned(
                  top: MediaQuery.of(context).padding.top + 8.0,
                  left: 16.0,
                  right: 16.0,
                  child: _isSearching
                      ? Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xCC000000),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.search_rounded, color: Colors.white, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _searchController,
                                  autofocus: true,
                                  style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
                                  decoration: InputDecoration(
                                    hintText: 'Search posts...',
                                    hintStyle: GoogleFonts.inter(color: Colors.white70, fontSize: 14),
                                    border: InputBorder.none,
                                    isDense: true,
                                  ),
                                  onChanged: (val) => setState(() => _searchQuery = val),
                                ),
                              ),
                              GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _isSearching = false;
                                    _searchQuery = '';
                                    _searchController.clear();
                                  });
                                },
                                child: const Icon(Icons.close_rounded, color: Colors.white, size: 20),
                              ),
                            ],
                          ),
                        )
                      : Row(
                          children: [
                            _buildHeaderCircleButton(
                              icon: Icons.arrow_back_rounded,
                              onTap: widget.onBack,
                            ),
                            const Spacer(),
                            _buildHeaderCircleButton(
                              icon: Icons.search_rounded,
                              onTap: () {
                                setState(() {
                                  _isSearching = true;
                                });
                              },
                            ),
                            const SizedBox(width: 8.0),
                            _buildHeaderMoreOptionsButton(),
                          ],
                        ),
                ),

                // Overlapping Community Avatar Badge
                Positioned(
                  left: 20.0,
                  bottom: -28.0,
                  child: Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: widget.community.avatarBgColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3.5),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x14000000),
                          blurRadius: 8,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: widget.community.icon != null
                        ? Icon(
                            widget.community.icon,
                            color: Colors.white,
                            size: 28,
                          )
                        : Text(
                            widget.community.avatarText,
                            style: GoogleFonts.manrope(
                              fontSize: 20.0,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                  ),
                ),
              ],
            ),

            // Main Info Header Section below Banner
            Padding(
              padding: const EdgeInsets.fromLTRB(20.0, 36.0, 20.0, 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Title & Join / Notification Action Row
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.community.name,
                          style: GoogleFonts.manrope(
                            fontSize: 22.0,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF152C22),
                            letterSpacing: -0.3,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 12.0),

                      // Joined / Join Button
                      if (!_isJoined)
                        OutlinedButton.icon(
                          onPressed: _toggleJoin,
                          icon: const Icon(
                            Icons.add_rounded,
                            size: 16,
                          ),
                          label: Text(
                            'Join',
                            style: GoogleFonts.inter(
                              fontSize: 13.0,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: const Color(0xFF184938),
                            foregroundColor: Colors.white,
                            side: const BorderSide(
                              color: Color(0xFF184938),
                            ),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16.0,
                              vertical: 8.0,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20.0),
                            ),
                          ),
                        ),

                      // Chat Button (only visible if joined)
                      if (_isJoined && _chatRoomId != null) ...[
                        const SizedBox(width: 8.0),
                        ElevatedButton.icon(
                          onPressed: _isLoadingChat ? null : _openCommunityChat,
                          icon: _isLoadingChat
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  _isChatParticipant
                                      ? Icons.chat_bubble_rounded
                                      : Icons.chat_bubble_outline_rounded,
                                  size: 16,
                                ),
                          label: Text(
                            _isChatParticipant ? 'Open Chat' : 'Join Chat',
                            style: GoogleFonts.inter(
                              fontSize: 13.0,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF184938),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16.0,
                              vertical: 8.0,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20.0),
                            ),
                          ),
                        ),
                      ],

                      // Notification Bell Button (when joined)
                      if (_isJoined) ...[
                        const SizedBox(width: 8.0),
                        GestureDetector(
                          onTap: _showNotificationSheet,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFAFCFA),
                              shape: BoxShape.circle,
                              border: Border.all(color: const Color(0xFFE5EBE6)),
                            ),
                            child: Icon(
                              _notificationBellIcon,
                              size: 18,
                              color: const Color(0xFF152C22),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10.0),

                  // Tag Badges Row
                  Wrap(
                    spacing: 6.0,
                    runSpacing: 6.0,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8.0,
                          vertical: 3.0,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF5EF),
                          borderRadius: BorderRadius.circular(8.0),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.language_rounded,
                              size: 12,
                              color: Color(0xFF184938),
                            ),
                            const SizedBox(width: 4.0),
                            Text(
                              () {
                                final rawType = widget.community.stats.split('·').first.trim();
                                return (rawType.toLowerCase() == 'public' || 
                                        rawType.toLowerCase() == 'private' || 
                                        rawType.toLowerCase() == 'restricted')
                                    ? rawType
                                    : 'Public';
                              }(),
                              style: GoogleFonts.inter(
                                fontSize: 11.0,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF184938),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ...widget.community.topics.map((topic) {
                        final formattedTopic = topic.startsWith('#') ? topic : '#$topic';
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8.0,
                            vertical: 3.0,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF5EF),
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                          child: Text(
                            formattedTopic,
                            style: GoogleFonts.inter(
                              fontSize: 11.0,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF184938),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                  const SizedBox(height: 12.0),

                  // Description Text
                  Text(
                    widget.community.description,
                    style: GoogleFonts.inter(
                      fontSize: 13.0,
                      color: const Color(0xFF5E7065),
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 18.0),

                  // Stats Metric Cards Grid (Riders / Online now)
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(14.0),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFAFCFA),
                            borderRadius: BorderRadius.circular(14.0),
                            border: Border.all(color: const Color(0xFFE5EBE6)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '2.4k',
                                style: GoogleFonts.manrope(
                                  fontSize: 18.0,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF152C22),
                                ),
                              ),
                              const SizedBox(height: 1.0),
                              Text(
                                'Riders',
                                style: GoogleFonts.inter(
                                  fontSize: 11.0,
                                  color: const Color(0xFF75877C),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12.0),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(14.0),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFAFCFA),
                            borderRadius: BorderRadius.circular(14.0),
                            border: Border.all(color: const Color(0xFFE5EBE6)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '126',
                                style: GoogleFonts.manrope(
                                  fontSize: 18.0,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF152C22),
                                ),
                              ),
                              const SizedBox(height: 1.0),
                              Text(
                                'Online now',
                                style: GoogleFonts.inter(
                                  fontSize: 11.0,
                                  color: const Color(0xFF75877C),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20.0),

                  // Feed Sorting Filter Tabs Bar (Hot, New, Top)
                  Row(
                    children: ['Hot', 'New', 'Top'].map((tab) {
                      final bool isSelected = _selectedTab == tab;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: GestureDetector(
                          onTap: () => setState(() => _selectedTab = tab),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16.0,
                              vertical: 8.0,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF184938)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(20.0),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFF184938)
                                    : const Color(0xFFE5EBE6),
                              ),
                            ),
                            child: Text(
                              tab,
                              style: GoogleFonts.inter(
                                fontSize: 12.0,
                                fontWeight:
                                    isSelected ? FontWeight.w700 : FontWeight.w500,
                                color: isSelected
                                    ? Colors.white
                                    : const Color(0xFF5E7065),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),

            // Posts List Feed
            if (_isLoadingPosts)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(40.0),
                  child: CircularProgressIndicator(color: Color(0xFF184938)),
                ),
              )
            else if (_filteredPosts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 40.0),
                child: Center(
                  child: Column(
                    children: [
                      Icon(
                        _searchQuery.isEmpty ? Icons.post_add_rounded : Icons.search_off_rounded, 
                        size: 48, 
                        color: const Color(0xFFD4E5D7)
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _searchQuery.isEmpty ? 'No posts yet' : 'No results found',
                        style: GoogleFonts.manrope(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF152C22),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _searchQuery.isEmpty 
                          ? 'Be the first to share something with this community!'
                          : 'Try a different search term.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF75877C),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20.0),
                itemCount: _filteredPosts.length,
                separatorBuilder: (_, __) => const SizedBox(height: 16.0),
                itemBuilder: (context, index) {
                  final post = _filteredPosts[index];
                  return _buildPostCard(post);
                },
              ),

            const SizedBox(height: 80.0),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showCreatePostSheet,
        backgroundColor: const Color(0xFF184938),
        foregroundColor: Colors.white,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24.0),
        ),
        icon: const Icon(Icons.add_rounded, size: 20),
        label: Text(
          'New post',
          style: GoogleFonts.manrope(
            fontSize: 14.0,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  bool _isCurrentCreator() {
    String? myId;
    try {
      final repo = context.read<AccountRepository>();
      if (repo is SupabaseAccountRepository) {
        myId = repo.client.auth.currentUser?.id;
      }
    } catch (_) {}
    try {
      myId ??= ChatService().currentUser?.id;
    } catch (_) {}

    if (myId == null) return false;

    if (widget.community.creatorId != null && widget.community.creatorId!.isNotEmpty) {
      return widget.community.creatorId == myId;
    }

    return false;
  }

  Future<void> _handleDeleteCommunity() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Delete Community?',
          style: GoogleFonts.manrope(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: const Color(0xFF191C1E),
          ),
        ),
        content: Text(
          'Are you sure you want to delete ${widget.community.name}? This action cannot be undone and will permanently remove all posts, comments, and chat rooms associated with this community.',
          style: GoogleFonts.inter(
            fontSize: 14,
            color: const Color(0xFF404944),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF707973),
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              'Delete',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Deleting ${widget.community.name}...'),
        duration: const Duration(seconds: 2),
      ),
    );

    try {
      final repo = context.read<AccountRepository>();
      await repo.deleteCommunity(widget.community.id);

      if (!mounted) return;

      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${widget.community.name} has been deleted.'),
          backgroundColor: const Color(0xFF184938),
        ),
      );

      widget.onCommunityJoinedChanged?.call();
      widget.onBack();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to delete community: ${e.toString()}'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _handleLeaveCommunity() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Leave Community?',
          style: GoogleFonts.manrope(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: const Color(0xFF191C1E),
          ),
        ),
        content: Text(
          'Are you sure you want to leave ${widget.community.name}?',
          style: GoogleFonts.inter(
            fontSize: 14,
            color: const Color(0xFF404944),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF707973),
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              'Leave',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    _toggleJoin();
  }

  Widget _buildHeaderMoreOptionsButton() {
    final isCreator = _isCurrentCreator();

    return PopupMenuButton<String>(
      offset: const Offset(0, 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Container(
        width: 36,
        height: 36,
        decoration: const BoxDecoration(
          color: Color(0x66000000),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.more_vert_rounded,
          color: Colors.white,
          size: 18,
        ),
      ),
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          value: 'settings',
          child: Row(
            children: [
              const Icon(Icons.settings_outlined, color: Color(0xFF184938), size: 20),
              const SizedBox(width: 8),
              Text(
                'Community Info',
                style: GoogleFonts.inter(
                  color: const Color(0xFF184938),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(),
        if (isCreator)
          PopupMenuItem<String>(
            value: 'delete',
            child: Row(
              children: [
                const Icon(Icons.delete_outline_rounded, color: Colors.red, size: 20),
                const SizedBox(width: 8),
                Text(
                  'Delete Community',
                  style: GoogleFonts.inter(
                    color: Colors.red,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        if (!isCreator && _isJoined)
          PopupMenuItem<String>(
            value: 'leave',
            child: Row(
              children: [
                const Icon(Icons.exit_to_app_rounded, color: Colors.red, size: 20),
                const SizedBox(width: 8),
                Text(
                  'Leave Community',
                  style: GoogleFonts.inter(
                    color: Colors.red,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        PopupMenuItem<String>(
          value: 'share',
          child: Row(
            children: [
              const Icon(Icons.share_outlined, color: Color(0xFF184938), size: 20),
              const SizedBox(width: 8),
              Text(
                'Share Community',
                style: GoogleFonts.inter(
                  color: const Color(0xFF184938),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        if (!isCreator)
          PopupMenuItem<String>(
            value: 'report',
            child: Row(
              children: [
                const Icon(Icons.flag_outlined, color: Color(0xFF5E7065), size: 20),
                const SizedBox(width: 8),
                Text(
                  'Report Community',
                  style: GoogleFonts.inter(
                    color: const Color(0xFF5E7065),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
      ],
      onSelected: (value) {
        if (value == 'settings') {
          _showCommunitySettingsSheet();
        } else if (value == 'delete') {
          _handleDeleteCommunity();
        } else if (value == 'leave') {
          _handleLeaveCommunity();
        } else if (value == 'share') {
          final shareUrl = 'https://ridewise.app/c/${widget.community.id}';
          Clipboard.setData(ClipboardData(text: shareUrl));
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Community link copied to clipboard!'),
              backgroundColor: const Color(0xFF184938),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          );
        } else if (value == 'report') {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Community reported to moderators.')),
          );
        }
      },
    );
  }

  Widget _buildHeaderCircleButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: const BoxDecoration(
          color: Color(0x66000000),
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon,
          color: Colors.white,
          size: 18,
        ),
      ),
    );
  }

  Widget _buildPostOptions(CommunityPost post) {
    String? myId;
    try {
      final repo = context.read<AccountRepository>();
      if (repo is SupabaseAccountRepository) {
        myId = repo.client.auth.currentUser?.id;
      }
    } catch (_) {}
    try {
      myId ??= ChatService().currentUser?.id;
    } catch (_) {}
    final isAuthor = post.authorId == myId;

    return PopupMenuButton<String>(
      icon: const Icon(
        Icons.more_vert_rounded,
        size: 18,
        color: Color(0xFF8A998E),
      ),
      itemBuilder: (context) => [
        if (isAuthor)
          PopupMenuItem(
            value: 'delete',
            child: Row(
              children: [
                const Icon(Icons.delete_outline_rounded, color: Colors.red, size: 20),
                const SizedBox(width: 8),
                Text('Delete', style: GoogleFonts.inter(color: Colors.red)),
              ],
            ),
          ),
        PopupMenuItem(
          value: 'report',
          child: Row(
            children: [
              const Icon(Icons.flag_outlined, color: Color(0xFF5E7065), size: 20),
              const SizedBox(width: 8),
              Text('Report', style: GoogleFonts.inter()),
            ],
          ),
        ),
      ],
      onSelected: (value) async {
        if (value == 'delete') {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(
                'Delete Post?',
                style: GoogleFonts.manrope(fontWeight: FontWeight.w800),
              ),
              content: const Text(
                'Are you sure you want to delete this post? This action cannot be undone.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.inter(color: const Color(0xFF5E7065)),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(
                    'Delete',
                    style: GoogleFonts.inter(
                      color: Colors.red,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          );

          if (confirmed == true) {
            if (!mounted) return;
            final repo = context.read<AccountRepository>();
            try {
              await repo.deletePost(post.id);
              if (mounted) _loadPosts();
            } catch (e) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Failed to delete post')),
                );
              }
            }
          }
        } else if (value == 'report') {
          final reason = await showDialog<String>(
            context: context,
            builder: (context) => SimpleDialog(
              title: Text(
                'Report Post',
                style: GoogleFonts.manrope(fontWeight: FontWeight.w800),
              ),
              children: [
                'Spam',
                'Harassment',
                'Inappropriate Content',
                'Misleading Information',
                'Other',
              ].map((r) {
                return SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, r),
                  child: Text(r, style: GoogleFonts.inter()),
                );
              }).toList(),
            ),
          );

          if (reason != null && mounted) {
            final repo = context.read<AccountRepository>();
            try {
              await repo.reportPost(post.id, reason);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                        'Post reported. Thank you for keeping RideWise safe.'),
                    backgroundColor: Color(0xFF184938),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            } catch (e) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Failed to report post')),
                );
              }
            }
          }
        }
      },
    );
  }

  void _showPrivacyRulesSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.0)),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (context, scrollController) {
            return SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE4ECE5),
                        borderRadius: BorderRadius.circular(2.0),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24.0),
                  Text(
                    'Privacy & Rules',
                    style: GoogleFonts.manrope(
                      fontSize: 20.0,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF152C22),
                    ),
                  ),
                  const SizedBox(height: 16.0),
                  
                  // Privacy Section
                  _buildSectionHeader('Privacy Type'),
                  _buildPrivacyInfoTile(),
                  
                  const SizedBox(height: 24.0),
                  
                  // Rules Section
                  _buildSectionHeader('Community Rules'),
                  _buildRuleTile(
                    number: '1',
                    title: 'Be respectful',
                    description: 'No harassment, hate speech, or bullying. Treat others with dignity.',
                  ),
                  _buildRuleTile(
                    number: '2',
                    title: 'Stay on topic',
                    description: 'Keep discussions relevant to the community\'s main topics.',
                  ),
                  _buildRuleTile(
                    number: '3',
                    title: 'No spam or self-promotion',
                    description: 'Avoid excessive posting of ads or unrelated links.',
                  ),
                  _buildRuleTile(
                    number: '4',
                    title: 'Protect privacy',
                    description: 'Do not share personal information about yourself or others.',
                  ),
                  
                  if (widget.community.isMature) ...[
                    const SizedBox(height: 16.0),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.red.shade100),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.explicit_outlined, color: Colors.red),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'This community is marked as 18+. Adult content may be present.',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                color: Colors.red.shade900,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  
                  const SizedBox(height: 40.0),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Text(
        title,
        style: GoogleFonts.manrope(
          fontSize: 16.0,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF152C22),
        ),
      ),
    );
  }

  Widget _buildPrivacyInfoTile() {
    final type = widget.community.type;
    String iconPath = Icons.public_rounded.toString(); // Placeholder
    IconData iconData = Icons.public_rounded;
    String description = '';

    if (type == 'Public') {
      iconData = Icons.public_rounded;
      description = 'Anyone can view, post, and comment in this community.';
    } else if (type == 'Restricted') {
      iconData = Icons.visibility_outlined;
      description = 'Anyone can view this community, but only approved members can post.';
    } else if (type == 'Private') {
      iconData = Icons.lock_outline_rounded;
      description = 'Only approved members can view and participate in this community.';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9F6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5EBE6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(iconData, color: const Color(0xFF184938), size: 24),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  type,
                  style: GoogleFonts.manrope(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF152C22),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF5E7065),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRuleTile({
    required String number,
    required String title,
    required String description,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: const BoxDecoration(
              color: Color(0xFFEEF5EF),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              number,
              style: GoogleFonts.manrope(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF184938),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.manrope(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF152C22),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF75877C),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showCommunitySettingsSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.0)),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (context, scrollController) {
            return SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE4ECE5),
                        borderRadius: BorderRadius.circular(2.0),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24.0),
                  Row(
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: widget.community.avatarBgColor,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: widget.community.icon != null
                            ? Icon(widget.community.icon, color: Colors.white, size: 32)
                            : Text(
                                widget.community.avatarText,
                                style: GoogleFonts.manrope(
                                  fontSize: 24.0,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                      ),
                      const SizedBox(width: 16.0),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.community.name,
                              style: GoogleFonts.manrope(
                                fontSize: 20.0,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF152C22),
                              ),
                            ),
                            Text(
                              widget.community.stats,
                              style: GoogleFonts.inter(
                                fontSize: 13.0,
                                color: const Color(0xFF75877C),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24.0),
                  Text(
                    'Description',
                    style: GoogleFonts.manrope(
                      fontSize: 16.0,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF152C22),
                    ),
                  ),
                  const SizedBox(height: 8.0),
                  Text(
                    widget.community.description,
                    style: GoogleFonts.inter(
                      fontSize: 14.0,
                      color: const Color(0xFF5E7065),
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 24.0),
                  const Divider(),
                  _buildSettingsTile(
                    icon: Icons.notifications_outlined,
                    title: 'Notifications',
                    subtitle: _notificationSetting,
                    onTap: () {
                      Navigator.pop(context);
                      _showNotificationSheet();
                    },
                  ),
                  _buildSettingsTile(
                    icon: Icons.shield_outlined,
                    title: 'Privacy & Rules',
                    subtitle: widget.community.type,
                    onTap: () {
                      Navigator.pop(context);
                      _showPrivacyRulesSheet();
                    },
                  ),
                  _buildSettingsTile(
                    icon: Icons.share_outlined,
                    title: 'Share Community',
                    onTap: () {
                      Navigator.pop(context);
                      final shareUrl = 'https://ridewise.app/c/${widget.community.id}';
                      Clipboard.setData(ClipboardData(text: shareUrl));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Community link copied to clipboard!'),
                          backgroundColor: const Color(0xFF184938),
                          behavior: SnackBarBehavior.floating,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      );
                    },
                  ),
                  if (_isJoined)
                    _buildSettingsTile(
                      icon: Icons.exit_to_app_rounded,
                      title: 'Leave Community',
                      titleColor: Colors.red,
                      onTap: () {
                        Navigator.pop(context);
                        _handleLeaveCommunity();
                      },
                    ),
                  const SizedBox(height: 40.0),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSettingsTile({
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
    Color? titleColor,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFFF7F9F6),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: titleColor ?? const Color(0xFF184938), size: 20),
      ),
      title: Text(
        title,
        style: GoogleFonts.manrope(
          fontSize: 15.0,
          fontWeight: FontWeight.w600,
          color: titleColor ?? const Color(0xFF152C22),
        ),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle,
              style: GoogleFonts.inter(fontSize: 12.0, color: const Color(0xFF75877C)),
            )
          : null,
      trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFFBDC8C0)),
      onTap: onTap,
    );
  }

  Widget _buildPostCard(CommunityPost post) {
    return GestureDetector(
      onTap: () => _openPostComments(post),
      child: Container(
        padding: const EdgeInsets.all(16.0),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16.0),
          border: Border.all(color: const Color(0xFFE5EBE6)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x06000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Author Header Row
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(
                    color: Color(0xFFEEF5EF),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.person_outline_rounded,
                    size: 16,
                    color: Color(0xFF152C22),
                  ),
                ),
                const SizedBox(width: 8.0),
                Text(
                  'u/${post.authorUsername}',
                  style: GoogleFonts.inter(
                    fontSize: 12.0,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF152C22),
                  ),
                ),
                const SizedBox(width: 6.0),
                Text(
                  '· ${timeago.format(post.createdAt, locale: 'en_short')}',
                  style: GoogleFonts.inter(
                    fontSize: 11.0,
                    color: const Color(0xFF75877C),
                  ),
                ),
                const SizedBox(width: 11.0),
                const Spacer(),
                _buildPostOptions(post),
              ],
            ),
            const SizedBox(height: 10.0),

            // Post Title
            Text(
              post.title,
              style: GoogleFonts.manrope(
                fontSize: 15.0,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF152C22),
                height: 1.35,
              ),
            ),

            if (post.bodyText != null && post.bodyText!.isNotEmpty) ...[
              const SizedBox(height: 6.0),
              Text(
                post.bodyText!,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 13.0,
                  color: const Color(0xFF5E7065),
                  height: 1.4,
                ),
              ),
            ],

            if (post.postType == 'link' && post.linkUrl != null) ...[
              const SizedBox(height: 12.0),
              GestureDetector(
                onTap: () async {
                  final uri = Uri.parse(post.linkUrl!);
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri);
                  }
                },
                child: Container(
                  padding: const EdgeInsets.all(12.0),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F9F6),
                    borderRadius: BorderRadius.circular(12.0),
                    border: Border.all(color: const Color(0xFFE5EBE6)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.link_rounded,
                          size: 20, color: Color(0xFF184938)),
                      const SizedBox(width: 8.0),
                      Expanded(
                        child: Text(
                          post.linkUrl!,
                          style: GoogleFonts.inter(
                            fontSize: 12.0,
                            color: const Color(0xFF184938),
                            decoration: TextDecoration.underline,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],

            if (post.postType == 'photo' && post.imageUrl != null) ...[
              const SizedBox(height: 12.0),
              ClipRRect(
                borderRadius: BorderRadius.circular(14.0),
                child: Image.network(
                  post.imageUrl!,
                  height: 200.0,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    height: 200,
                    color: const Color(0xFFEEF5EF),
                    child: const Icon(Icons.image_not_supported_rounded,
                        color: Color(0xFF8A998E)),
                  ),
                ),
              ),
            ],

            if (post.postType == 'video' && post.imageUrl != null) ...[
              const SizedBox(height: 12.0),
              ClipRRect(
                borderRadius: BorderRadius.circular(14.0),
                child: VideoPostPlayer(videoUrl: post.imageUrl!),
              ),
            ],

            const SizedBox(height: 14.0),

            // Upvote & Comments Action Row
            Row(
              children: [
                // Upvote Button Pill
                GestureDetector(
                  onTap: () => _toggleUpvote(post),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12.0,
                      vertical: 6.0,
                    ),
                    decoration: BoxDecoration(
                      color: post.isUpvoted
                          ? const Color(0xFFEEF5EF)
                          : const Color(0xFFFAFCFA),
                      borderRadius: BorderRadius.circular(20.0),
                      border: Border.all(
                        color: post.isUpvoted
                            ? const Color(0xFF86CE90)
                            : const Color(0xFFE5EBE6),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.arrow_upward_rounded,
                          size: 14,
                          color: post.isUpvoted
                              ? const Color(0xFF184938)
                              : const Color(0xFF5E7065),
                        ),
                        const SizedBox(width: 4.0),
                        Text(
                          '${post.upvotes}',
                          style: GoogleFonts.inter(
                            fontSize: 12.0,
                            fontWeight: FontWeight.w700,
                            color: post.isUpvoted
                                ? const Color(0xFF184938)
                                : const Color(0xFF152C22),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10.0),

                // Comment Count Pill
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12.0,
                    vertical: 6.0,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAFCFA),
                    borderRadius: BorderRadius.circular(20.0),
                    border: Border.all(color: const Color(0xFFE5EBE6)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 14,
                        color: Color(0xFF5E7065),
                      ),
                      const SizedBox(width: 4.0),
                      Text(
                        '${post.commentsCount}',
                        style: GoogleFonts.inter(
                          fontSize: 12.0,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF152C22),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
