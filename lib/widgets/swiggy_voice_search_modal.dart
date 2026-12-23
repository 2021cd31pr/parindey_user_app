import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import '../theme/app_colors.dart';

class SwiggyVoiceSearchModal extends StatefulWidget {
  const SwiggyVoiceSearchModal({super.key});

  static Future<String?> show(BuildContext context) {
    return showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (context) => const SwiggyVoiceSearchModal(),
    );
  }

  @override
  State<SwiggyVoiceSearchModal> createState() => _SwiggyVoiceSearchModalState();
}

class _SwiggyVoiceSearchModalState extends State<SwiggyVoiceSearchModal> with SingleTickerProviderStateMixin {
  late stt.SpeechToText _speech;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  bool _isListening = false;
  String _spokenText = '';
  String _statusMessage = 'Initializing Voice Search...';

  @override
  void initState() {
    super.initState();
    _speech = stt.SpeechToText();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.85, end: 1.25).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _initAndStartListening();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _speech.stop();
    super.dispose();
  }

  Future<void> _initAndStartListening() async {
    try {
      bool available = await _speech.initialize(
        onStatus: (status) {
          if (mounted) {
            setState(() {
              if (status == 'listening') {
                _statusMessage = 'Listening... Speak food or restaurant name';
                _isListening = true;
              } else if (status == 'notListening' || status == 'done') {
                _isListening = false;
                if (_spokenText.trim().isNotEmpty) {
                  Navigator.pop(context, _spokenText.trim());
                } else {
                  _statusMessage = 'Tap microphone to speak again';
                }
              }
            });
          }
        },
        onError: (errorNotification) {
          if (mounted) {
            setState(() {
              _isListening = false;
              _statusMessage = 'Could not hear clearly. Tap microphone to try again.';
            });
          }
        },
      );

      if (available && mounted) {
        _startListening();
      } else if (mounted) {
        setState(() {
          _statusMessage = 'Voice search is unavailable on this device.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusMessage = 'Microphone permission required for voice search.';
        });
      }
    }
  }

  void _startListening() {
    setState(() {
      _spokenText = '';
      _isListening = true;
      _statusMessage = 'Listening... Speak food or restaurant name';
    });

    _speech.listen(
      onResult: (result) {
        if (mounted) {
          setState(() {
            _spokenText = result.recognizedWords;
          });
          if (result.finalResult && _spokenText.trim().isNotEmpty) {
            Future.delayed(const Duration(milliseconds: 300), () {
              if (mounted) {
                Navigator.pop(context, _spokenText.trim());
              }
            });
          }
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    const primaryColor = AppColors.royalNavy;

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        backgroundColor: Colors.white,
        elevation: 8,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'Voice Search 🎙️',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: AppColors.midnightSlate),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const Divider(),
                const SizedBox(height: 20),

                // Animated Pulsing Microphone Button
                GestureDetector(
                  onTap: () {
                    if (!_isListening) {
                      _startListening();
                    }
                  },
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (_isListening)
                        AnimatedBuilder(
                          animation: _pulseController,
                          builder: (context, child) {
                            return Transform.scale(
                              scale: _pulseAnimation.value * 1.2,
                              child: Container(
                                width: 76,
                                height: 76,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: primaryColor.withValues(alpha: 0.25),
                                ),
                              ),
                            );
                          },
                        ),
                      Container(
                        width: 60,
                        height: 60,
                        decoration: const BoxDecoration(
                          color: primaryColor,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3)),
                          ],
                        ),
                        child: Icon(
                          _isListening ? Icons.mic : Icons.mic_none,
                          color: Colors.white,
                          size: 30,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 18),

                // Status Message
                Text(
                  _statusMessage,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),

                const SizedBox(height: 12),

                // Real-Time Recognized Spoken Text
                if (_spokenText.isNotEmpty) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.lightBlueTint,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.borderBlueTint),
                    ),
                    child: Text(
                      '"$_spokenText"',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: primaryColor),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => Navigator.pop(context, _spokenText.trim()),
                      child: Text(
                        'SEARCH "$_spokenText"',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
