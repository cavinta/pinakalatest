import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'dart:async';
import 'dart:io';
import '../../models/chat_models.dart';

import '../../services/chat_service.dart';
import '../../services/account_repository.dart';
import '../profile_screen.dart';
import 'find_users_screen.dart';

class ChatPage extends StatefulWidget {
  final String roomId;
  final ChatParticipant otherParticipant;
  final String? roomName;
  final bool isGroup;
  final String? communityId;

  const ChatPage({
    super.key,
    required this.roomId,
    required this.otherParticipant,
    this.roomName,
    this.isGroup = false,
    this.communityId,
  });

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();
  final ChatService _chatService = ChatService();
  final ImagePicker _picker = ImagePicker();
  final TextRecognizer _textRecognizer = TextRecognizer();
  Timer? _typingTimer;
  ContactRelationship? _relationship;


  @override
  void initState() {
    super.initState();
    _chatService.setActiveRoom(widget.roomId);
    if (!widget.isGroup && widget.communityId == null && widget.roomName == null) {
      _checkRelationship();
    }
  }

  Future<void> _checkRelationship() async {
    final repo = _chatService.accountRepository;
    if (repo == null || widget.otherParticipant.id == 'group') return;

    try {
      final rel = await repo.getContactRelationship(widget.otherParticipant.id);
      if (mounted) {
        setState(() {
          _relationship = rel;
        });
      }
    } catch (e) {
      debugPrint('Error checking relationship: $e');
    }
  }

  @override
  void dispose() {
    _chatService.setActiveRoom(null);
    _messageController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    _typingTimer?.cancel();
    _textRecognizer.close();
    super.dispose();
  }

  void _sendMessage() {
    final text = _messageController.text.trim();
    if (text.isEmpty) {
      _sendLike();
      return;
    }

    _chatService.setTypingStatus(widget.roomId, false);
    _typingTimer?.cancel();

    _chatService.sendMessage(
      widget.roomId,
      text,
    );
    _messageController.clear();
    setState(() {}); // Clear the send/like button state
    _scrollToBottom();
    _focusNode.requestFocus();
  }

  void _sendLike() {
    _chatService.sendMessage(
      widget.roomId,
      '👍',
      type: 'like',
    );
    _scrollToBottom();
  }

  void _showAttachmentMenu() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 24),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Share Content',
              style: GoogleFonts.manrope(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: const Color(0xFF152C22),
              ),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildAttachmentOption(
                  icon: Icons.image_rounded,
                  color: const Color(0xFF673AB7),
                  label: 'Gallery',
                  onTap: () {
                    Navigator.pop(context);
                    _pickImage(ImageSource.gallery);
                  },
                ),
                _buildAttachmentOption(
                  icon: Icons.camera_alt_rounded,
                  color: const Color(0xFFE91E63),
                  label: 'Camera',
                  onTap: () {
                    Navigator.pop(context);
                    _pickImage(ImageSource.camera);
                  },
                ),
                _buildAttachmentOption(
                  icon: Icons.videocam_rounded,
                  color: const Color(0xFFFF5722),
                  label: 'Video',
                  onTap: () {
                    Navigator.pop(context);
                    _pickVideo();
                  },
                ),
                _buildAttachmentOption(
                  icon: Icons.text_snippet_rounded,
                  color: const Color(0xFF607D8B),
                  label: 'Live Caption',
                  onTap: () {
                    Navigator.pop(context);
                    _pickImage(ImageSource.camera, useOCR: true);
                  },
                ),
                _buildAttachmentOption(
                  icon: Icons.insert_drive_file_rounded,
                  color: const Color(0xFF2196F3),
                  label: 'File',
                  onTap: () {
                    Navigator.pop(context);
                    _pickFile();
                  },
                ),
                _buildAttachmentOption(
                  icon: Icons.location_on_rounded,
                  color: const Color(0xFF4CAF50),
                  label: 'Location',
                  onTap: () {
                    Navigator.pop(context);
                    // Location sharing to be implemented
                  },
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildAttachmentOption({
    required IconData icon,
    required Color color,
    required String label,
    required VoidCallback onTap,
  }) {
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: color, size: 30),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF5E7065),
          ),
        ),
      ],
    );
  }

  Future<String?> _showCaptionDialog(String? initialText) async {
    final controller = TextEditingController(text: initialText);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text('Add Caption', style: GoogleFonts.manrope(fontWeight: FontWeight.bold)),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            hintText: 'Enter caption...',
            border: OutlineInputBorder(),
            focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Color(0xFF184938))),
          ),
          maxLines: 3,
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Send', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF184938))),
          ),
        ],
      ),
    );
  }

  Future<void> _pickVideo() async {
    try {
      final XFile? video = await _picker.pickVideo(
        source: ImageSource.camera,
        maxDuration: const Duration(minutes: 2),
      );
      if (video != null && mounted) {
        final caption = await _showCaptionDialog(null);
        if (caption == null) return;

        await _chatService.sendMessage(
          widget.roomId,
          caption.isEmpty ? 'Video' : caption,
          type: 'video',
          filePath: video.path,
        );
        _scrollToBottom();
      }
    } catch (e) {
      debugPrint('Error picking video: $e');
    }
  }

  Future<void> _pickFile() async {
    try {
      final result = await FilePicker.pickFiles();
      if (result != null && result.isNotEmpty && result.first.path != null) {
        final filePath = result.first.path!;
        final fileName = result.first.name;

        await _chatService.sendMessage(
          widget.roomId,
          fileName,
          type: 'file',
          filePath: filePath,
        );
        _scrollToBottom();
      }
    } catch (e) {
      debugPrint('Error picking file: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error picking file: $e')),
        );
      }
    }
  }

  Future<void> _pickImage(ImageSource source, {bool useOCR = false}) async {
    try {
      final XFile? image = await _picker.pickImage(
        source: source,
        imageQuality: 70,
      );
      if (image != null && mounted) {
        String? suggestedCaption;
        if (useOCR) {
          final inputImage = InputImage.fromFilePath(image.path);
          final recognizedText = await _textRecognizer.processImage(inputImage);
          suggestedCaption = recognizedText.text.trim();
        }

        final caption = await _showCaptionDialog(suggestedCaption);
        if (caption == null) return;

        await _chatService.sendMessage(
          widget.roomId,
          caption.isEmpty ? 'Image' : caption,
          type: 'image',
          filePath: image.path,
        );
        _scrollToBottom();
      }
    } catch (e) {
      debugPrint('Error picking image: $e');
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _formatTime(DateTime timestamp) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(timestamp.year, timestamp.month, timestamp.day);
    
    final hour = timestamp.hour > 12 ? timestamp.hour - 12 : (timestamp.hour == 0 ? 12 : timestamp.hour);
    final minute = timestamp.minute.toString().padLeft(2, '0');
    final period = timestamp.hour >= 12 ? 'PM' : 'AM';
    final timeStr = '$hour:$minute $period';

    if (date == today) {
      return timeStr;
    } else if (date == today.subtract(const Duration(days: 1))) {
      return 'Yesterday, $timeStr';
    } else {
      return '${timestamp.day}/${timestamp.month}/${timestamp.year}, $timeStr';
    }
  }

  String _formatLastSeen(DateTime lastSeen) {
    final diff = DateTime.now().difference(lastSeen);
    if (diff.inMinutes < 1) return 'Active just now';
    if (diff.inMinutes < 60) return 'Active ${diff.inMinutes}m ago';
    if (diff.inHours < 24) return 'Active ${diff.inHours}h ago';
    return 'Active ${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    const Color chatBgColor = Color(0xFFF7F9F6);
    
    return Scaffold(
      backgroundColor: chatBgColor,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 1,
        surfaceTintColor: Colors.white,
        leadingWidth: 40,
        leading: Padding(
          padding: const EdgeInsets.only(left: 8.0),
          child: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Color(0xFF152C22), size: 20),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        titleSpacing: 8,
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(
                color: Color(0xFF184938),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                (widget.roomName ?? widget.otherParticipant.displayName)[0].toUpperCase(),
                style: GoogleFonts.manrope(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.roomName ?? widget.otherParticipant.displayName,
                    style: GoogleFonts.manrope(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF152C22),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  StreamBuilder<Set<String>>(
                    stream: _chatService.getTypingUsersStream(widget.roomId),
                    builder: (context, typingSnapshot) {
                      final isTyping = typingSnapshot.data?.contains(widget.otherParticipant.id) ?? false;
                      
                      if (isTyping) {
                        return Text(
                          'typing...',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: const Color(0xFF184938),
                            fontWeight: FontWeight.w600,
                            fontStyle: FontStyle.italic,
                          ),
                        );
                      }

                      return Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: widget.otherParticipant.isOnline 
                                  ? const Color(0xFF86CE90) 
                                  : const Color(0xFFBDC8C0),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            widget.otherParticipant.isOnline 
                                ? 'Active now' 
                                : (widget.otherParticipant.lastSeenAt != null 
                                    ? _formatLastSeen(widget.otherParticipant.lastSeenAt!)
                                    : 'Offline'),
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: const Color(0xFF75877C),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add_outlined, color: Color(0xFF5E7065)),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => FindUsersScreen(
                    accountRepository: _chatService.accountRepository!,
                    roomId: widget.roomId,
                  ),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.info_outline_rounded, color: Color(0xFF5E7065)),
            onPressed: _showChatInfoSheet,
          ),
          const SizedBox(width: 4),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1.0),
          child: Container(
            color: const Color(0xFFE5EBE6),
            height: 1.0,
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<List<ChatMessage>>(
              stream: _chatService.getMessagesStream(widget.roomId),
              builder: (context, snapshot) {
                final messages = snapshot.data ?? [];

                return Column(
                  children: [
                    if (!widget.isGroup && widget.communityId == null && widget.roomName == null && _relationship != null && !_relationship!.isMutual)
                      _buildMutualRequirementBanner(),
                    Expanded(
                      child: ListView.builder(
                        controller: _scrollController,
                        reverse: true,
                        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 10.0),
                        itemCount: messages.length + 1,
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return StreamBuilder<Set<String>>(
                              stream: _chatService.getTypingUsersStream(widget.roomId),
                              builder: (context, typingSnapshot) {
                                final isTyping = typingSnapshot.data?.contains(widget.otherParticipant.id) ?? false;
                                if (!isTyping) return const SizedBox.shrink();
                                
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 12.0),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 24,
                                        height: 24,
                                        margin: const EdgeInsets.only(right: 8),
                                        decoration: const BoxDecoration(
                                          color: Color(0xFFEEF5EF),
                                          shape: BoxShape.circle,
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          widget.otherParticipant.displayName[0].toUpperCase(),
                                          style: GoogleFonts.manrope(
                                            color: const Color(0xFF184938),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(16),
                                          border: Border.all(color: const Color(0xFFE8EDE9)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: List.generate(3, (i) => 
                                            Container(
                                              width: 4,
                                              height: 4,
                                              margin: const EdgeInsets.symmetric(horizontal: 1),
                                              decoration: const BoxDecoration(
                                                color: Color(0xFF184938),
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                              ],
                            ),
                            );
                          },
                        );
                      }

                      final msg = messages[index - 1];
                      final isSentByMe = msg.senderId == _chatService.currentUser?.id;
                      final timeStr = _formatTime(msg.createdAt);
                      
                      bool showTime = false;
                      if (index == messages.length) {
                        showTime = true;
                      } else if (_formatTime(messages[index].createdAt) != timeStr) {
                        showTime = true;
                      }

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (showTime) _buildTimestamp(timeStr),
                              GestureDetector(
                                onLongPress: msg.isDeleted ? null : () => _showDeleteDialog(msg),
                                child: msg.isDeleted
                                    ? _buildDeletedMessage(isSentByMe)
                                    : msg.messageType == 'like'
                                        ? _buildLikeMessage(isSentByMe)
                                        : msg.messageType == 'image'
                                            ? _buildImageMessage(msg.content, isSentByMe, msg.id)
                                            : msg.messageType == 'video'
                                                ? _buildVideoMessage(msg.content, isSentByMe, msg.id)
                                                : msg.messageType == 'file'
                                        ? GestureDetector(
                                            onTap: () => _openFile(msg.content),
                                            child: _buildFileMessage(msg.content, isSentByMe),
                                          )
                                        : _buildMessageBubble(msg.content, isSentByMe),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          _buildInputBar(),
        ],
      ),
    );
  }

  Future<void> _showDeleteDialog(ChatMessage msg) async {
    final isSentByMe = msg.senderId == _chatService.currentUser?.id;

    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete Message', style: GoogleFonts.manrope(fontWeight: FontWeight.bold)),
        content: Text(
          isSentByMe 
            ? 'Choose how you want to delete this message.' 
            : 'Are you sure you want to delete this message for yourself?',
          style: GoogleFonts.inter(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, null),
            child: Text('Cancel', style: GoogleFonts.manrope(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'me'),
            child: Text('Delete for Me', style: GoogleFonts.manrope(color: Colors.red)),
          ),
          if (isSentByMe)
            TextButton(
              onPressed: () => Navigator.pop(context, 'everyone'),
              child: Text('Delete for Everyone', style: GoogleFonts.manrope(color: Colors.red, fontWeight: FontWeight.bold)),
            ),
        ],
      ),
    );

    if (result != null && mounted) {
      try {
        await _chatService.deleteMessage(
          widget.roomId, 
          msg.id, 
          forEveryone: result == 'everyone'
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to delete message: $e')),
          );
        }
      }
    }
  }

  void _showMuteOptions(ChatRoom room) {
    if (room.isMuted) {
      _chatService.unmuteRoom(room.id);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Notifications unmuted')),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 24),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Mute Notifications',
              style: GoogleFonts.manrope(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: const Color(0xFF152C22),
              ),
            ),
            const SizedBox(height: 16),
            _buildMuteOption('8 Hours', 8),
            _buildMuteOption('1 Week', 168),
            _buildMuteOption('Indefinitely', null),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel', style: GoogleFonts.inter(color: Colors.grey)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMuteOption(String label, int? hours) {
    return ListTile(
      title: Text(label, textAlign: TextAlign.center, style: GoogleFonts.inter(fontWeight: FontWeight.w500)),
      onTap: () {
        Navigator.pop(context);
        _chatService.muteRoom(widget.roomId, durationHours: hours);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Muted for $label')),
        );
      },
    );
  }

  void _showChatInfoSheet() {
    final room = _chatService.chatRooms.firstWhere((r) => r.id == widget.roomId, orElse: () => ChatRoom(
      id: widget.roomId,
      isGroup: widget.isGroup,
      lastMessageAt: DateTime.now(),
      otherParticipant: widget.otherParticipant,
      name: widget.roomName,
    ));

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Container(
                width: 80,
                height: 80,
                decoration: const BoxDecoration(
                  color: Color(0xFF184938),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  (widget.roomName ?? widget.otherParticipant.displayName)[0].toUpperCase(),
                  style: GoogleFonts.manrope(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                widget.roomName ?? widget.otherParticipant.displayName,
                style: GoogleFonts.manrope(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF152C22),
                ),
              ),
              if (!widget.isGroup) ...[
                Text(
                  '@${widget.otherParticipant.username}',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    color: const Color(0xFF75877C),
                  ),
                ),
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildInfoAction(
                        icon: Icons.person_outline_rounded,
                        label: 'Profile',
                        onTap: () {
                          Navigator.pop(context);
                          _viewParticipantProfile();
                        },
                      ),
                      _buildInfoAction(
                        icon: room.isMuted ? Icons.notifications_off_rounded : Icons.notifications_none_rounded,
                        label: room.isMuted ? 'Unmute' : 'Mute',
                        onTap: () {
                          Navigator.pop(context);
                          _showMuteOptions(room);
                        },
                      ),
                      _buildInfoAction(
                        icon: Icons.search_rounded,
                        label: 'Search',
                        onTap: () {
                          Navigator.pop(context);
                          _showSearchInChat();
                        },
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined, color: Color(0xFF5E7065)),
                title: Text('Clear Chat History', style: GoogleFonts.inter(fontWeight: FontWeight.w500)),
                onTap: () {
                  Navigator.pop(context);
                  _confirmClearChat();
                },
              ),
              if (widget.isGroup)
                ListTile(
                  leading: const Icon(Icons.search_rounded, color: Color(0xFF5E7065)),
                  title: Text('Search in Chat', style: GoogleFonts.inter(fontWeight: FontWeight.w500)),
                  onTap: () {
                    Navigator.pop(context);
                    _showSearchInChat();
                  },
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: Colors.red),
                title: Text('Delete Chat', style: GoogleFonts.inter(color: Colors.red, fontWeight: FontWeight.w500)),
                onTap: () {
                  // TODO: Implement delete chat room
                },
              ),
              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }

  void _showSearchInChat() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ChatSearchSheet(roomId: widget.roomId, chatService: _chatService),
    );
  }

  Widget _buildInfoAction({required IconData icon, required String label, required VoidCallback onTap}) {
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(30),
          child: Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: const Color(0xFFF7F9F6),
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFE5EBE6)),
            ),
            child: Icon(icon, color: const Color(0xFF184938)),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12,
            color: const Color(0xFF5E7065),
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Future<void> _viewParticipantProfile() async {
    final repo = _chatService.accountRepository;
    if (repo == null) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator(color: Color(0xFF184938))),
    );

    try {
      final account = await repo.fetchAccountById(widget.otherParticipant.id);
      if (mounted) {
        Navigator.pop(context); // Dismiss loading
        if (account != null) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => ProfileScreen(
                account: account,
                repository: repo,
              ),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not find user profile')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading profile: $e')),
        );
      }
    }
  }

  Future<void> _confirmClearChat() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Clear Chat History', style: GoogleFonts.manrope(fontWeight: FontWeight.bold)),
        content: const Text('This will delete all messages in this chat for you. This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel', style: GoogleFonts.manrope(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Clear', style: GoogleFonts.manrope(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        await _chatService.clearChatHistory(widget.roomId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Chat history cleared')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to clear chat: $e')),
          );
        }
      }
    }
  }

  Widget _buildDeletedMessage(bool isSent) {
    return Align(
      alignment: isSent ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4.0),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.block, size: 14, color: Colors.grey.shade500),
              const SizedBox(width: 8),
              Text(
                'This message was deleted',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: Colors.grey.shade500,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openFile(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open file')),
        );
      }
    }
  }

  Widget _buildFileMessage(String fileName, bool isSent) {
    return Align(
      alignment: isSent ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4.0),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: isSent ? const Color(0xFF184938) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSent ? const Color(0xFF184938) : const Color(0xFFE8EDE9),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isSent ? Colors.white.withValues(alpha: 0.2) : const Color(0xFFEEF5EF),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.insert_drive_file_rounded,
                  color: isSent ? Colors.white : const Color(0xFF184938),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fileName,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: isSent ? Colors.white : const Color(0xFF152C22),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Tap to download',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: isSent ? Colors.white70 : const Color(0xFF5E7065),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLikeMessage(bool isSent) {
    return Align(
      alignment: isSent ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8.0),
        child: Icon(
          Icons.thumb_up_alt_rounded,
          color: const Color(0xFFFBC02D),
          size: 36,
          shadows: [
            Shadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoMessage(String content, bool isSent, String messageId) {
    final parts = content.split('|');
    final url = parts.length > 1 ? parts[1] : parts[0];
    final caption = parts.length > 1 ? parts[0] : (content.startsWith('http') ? null : content);

    return Align(
      alignment: isSent ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8.0),
        child: Column(
          crossAxisAlignment: isSent ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: () => _openVideo(url),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: 240,
                  height: 160,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    border: Border.all(color: const Color(0xFFE8EDE9)),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      const Icon(Icons.videocam_rounded, color: Colors.white54, size: 48),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.4),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 32),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (caption != null && caption != 'Video') ...[
              const SizedBox(height: 4),
              Container(
                constraints: const BoxConstraints(maxWidth: 240),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: isSent ? const Color(0xFF184938).withValues(alpha: 0.1) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  caption,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF152C22),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openVideo(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not play video')),
        );
      }
    }
  }

  Widget _buildImageMessage(String content, bool isSent, String messageId) {
    final parts = content.split('|');
    final url = parts.length > 1 ? parts[1] : parts[0];
    final caption = parts.length > 1 ? parts[0] : (content.startsWith('http') ? null : content);

    return Align(
      alignment: isSent ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8.0),
        child: Column(
          crossAxisAlignment: isSent ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: 240,
                constraints: const BoxConstraints(maxHeight: 320),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF5EF),
                  border: Border.all(color: const Color(0xFFE8EDE9)),
                ),
                child: Image.network(
                  url,
                  fit: BoxFit.cover,
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20.0),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF184938),
                        ),
                      ),
                    );
                  },
                  errorBuilder: (context, error, stackTrace) => const Icon(Icons.broken_image),
                ),
              ),
            ),
            if (caption != null && caption != 'Image') ...[
              const SizedBox(height: 4),
              Container(
                constraints: const BoxConstraints(maxWidth: 240),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: isSent ? const Color(0xFF184938).withValues(alpha: 0.1) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  caption,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF152C22),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTimestamp(String time) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16.0),
      child: Center(
        child: Text(
          time,
          style: GoogleFonts.inter(
            fontSize: 12,
            color: const Color(0xFF75877C),
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBubble(String text, bool isSent) {
    final screenWidth = MediaQuery.of(context).size.width;
    final double effectiveMaxWidth = screenWidth > 600 ? 500 : screenWidth * 0.8;

    return Align(
      alignment: isSent ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4.0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!isSent) ...[
              Container(
                width: 24,
                height: 24,
                margin: const EdgeInsets.only(bottom: 2, right: 8),
                decoration: const BoxDecoration(
                  color: Color(0xFFEEF5EF),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  widget.otherParticipant.displayName[0].toUpperCase(),
                  style: GoogleFonts.manrope(
                    color: const Color(0xFF184938),
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
            Flexible(
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: effectiveMaxWidth,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                decoration: BoxDecoration(
                  color: isSent ? const Color(0xFF184938) : Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(22),
                    topRight: const Radius.circular(22),
                    bottomLeft: Radius.circular(isSent ? 22 : 6),
                    bottomRight: Radius.circular(isSent ? 6 : 22),
                  ),
                  border: Border.all(
                    color: isSent ? const Color(0xFF184938) : const Color(0xFFE8EDE9),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Text(
                  text,
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    color: isSent ? Colors.white : const Color(0xFF152C22),
                    height: 1.5,
                  ),
                ),
              ),
            ),
            if (isSent) const SizedBox(width: 12),
          ],
        ),
      ),
    );
  }

  Widget _buildMutualRequirementBanner() {
    String message = 'You must be mutual contacts to message.';
    String actionText = 'Add Contact';
    bool showAction = true;

    if (_relationship!.iAddedThem && !_relationship!.theyAddedMe) {
      message = 'Waiting for ${_relationship!.theyAddedMe ? "confirmation" : "them to add you back"}.';
      actionText = 'Request Pending';
      showAction = false;
    } else if (_relationship!.theyAddedMe && !_relationship!.iAddedThem) {
      message = '${widget.otherParticipant.firstName ?? "User"} has added you.';
      actionText = 'Confirm';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      color: const Color(0xFFFFF9C4), // Light yellow
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline, color: Color(0xFFF57F17)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF5D4037),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          if (showAction) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  try {
                    await _chatService.accountRepository!.addContact(widget.otherParticipant.id);
                    _checkRelationship();
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Failed: $e')),
                      );
                    }
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF184938),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                child: Text(actionText),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInputBar() {
    final bool isMutual = widget.isGroup || widget.communityId != null || widget.roomName != null || (_relationship?.isMutual ?? true); // Default to true to not flicker
    final bool hasText = _messageController.text.trim().isNotEmpty;
    
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 12.0),
      decoration: BoxDecoration(
        color: isMutual ? Colors.white : Colors.grey.shade50,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        child: Opacity(
          opacity: isMutual ? 1.0 : 0.5,
          child: IgnorePointer(
            ignoring: !isMutual,
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.add_circle_outline_rounded, color: Color(0xFF5E7065), size: 24),
                  onPressed: _showAttachmentMenu,
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  icon: const Icon(Icons.camera_alt_outlined, color: Color(0xFF5E7065), size: 24),
                  onPressed: () => _pickImage(ImageSource.camera),
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  icon: const Icon(Icons.videocam_outlined, color: Color(0xFF5E7065), size: 24),
                  onPressed: _pickVideo,
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F9F6),
                      borderRadius: BorderRadius.circular(24.0),
                      border: Border.all(color: const Color(0xFFE4ECE5)),
                    ),
                    child: TextField(
                      controller: _messageController,
                      focusNode: _focusNode,
                      onChanged: (val) {
                        setState(() {});
                        _chatService.setTypingStatus(widget.roomId, true);
                        _typingTimer?.cancel();
                        _typingTimer = Timer(const Duration(seconds: 2), () {
                          _chatService.setTypingStatus(widget.roomId, false);
                        });
                      },
                      onSubmitted: (_) => _sendMessage(),
                      textInputAction: TextInputAction.send,
                      maxLines: null,
                      style: GoogleFonts.inter(fontSize: 14),
                      decoration: InputDecoration(
                        hintText: isMutual ? 'Message...' : 'Mutual contact required',
                        hintStyle: GoogleFonts.inter(
                          color: const Color(0xFF8A998E),
                          fontSize: 14,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedScale(
                  scale: hasText ? 1.0 : 0.9,
                  duration: const Duration(milliseconds: 200),
                  child: IconButton(
                    onPressed: _sendMessage,
                    icon: Icon(
                      hasText ? Icons.send_rounded : Icons.thumb_up_alt_rounded,
                      color: hasText ? const Color(0xFF184938) : const Color(0xFFFBC02D),
                      size: 26,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatSearchSheet extends StatefulWidget {
  final String roomId;
  final ChatService chatService;

  const _ChatSearchSheet({required this.roomId, required this.chatService});

  @override
  State<_ChatSearchSheet> createState() => _ChatSearchSheetState();
}

class _ChatSearchSheetState extends State<_ChatSearchSheet> {
  final TextEditingController _searchController = TextEditingController();
  List<ChatMessage> _results = [];
  bool _isSearching = false;

  void _onSearch(String query, List<ChatMessage> allMessages) {
    if (query.isEmpty) {
      setState(() {
        _results = [];
        _isSearching = false;
      });
      return;
    }

    final results = allMessages.where((m) => 
      !m.isDeleted && 
      m.messageType == 'text' && 
      m.content.toLowerCase().contains(query.toLowerCase())
    ).toList();

    setState(() {
      _results = results;
      _isSearching = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ChatMessage>>(
      stream: widget.chatService.getMessagesStream(widget.roomId),
      builder: (context, snapshot) {
        final allMessages = snapshot.data ?? [];

        return Container(
          height: MediaQuery.of(context).size.height * 0.75,
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        autofocus: true,
                        decoration: InputDecoration(
                          hintText: 'Search in this chat...',
                          prefixIcon: const Icon(Icons.search),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onChanged: (val) => _onSearch(val, allMessages),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _results.isEmpty
                  ? Center(
                      child: Text(
                        _isSearching ? 'No results found' : 'Type to search messages',
                        style: GoogleFonts.inter(color: Colors.grey),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _results.length,
                      itemBuilder: (context, index) {
                        final msg = _results[index];
                        return ListTile(
                          title: Text(msg.content, maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Text(_formatDate(msg.createdAt)),
                          onTap: () {
                            // Ideally scroll to this message, but for now just close
                            Navigator.pop(context);
                          },
                        );
                      },
                    ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _formatDate(DateTime dt) {
    return '${dt.day}/${dt.month} ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
  }
}
