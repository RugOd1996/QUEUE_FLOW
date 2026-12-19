import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:queue_flow/features/services/services_provider.dart';

import '../../core/error_mapper.dart';
import 'tickets_providers.dart';

class WalkInTicketScreen extends ConsumerStatefulWidget {
  final String establishmentId;

  const WalkInTicketScreen({super.key, required this.establishmentId});

  @override
  ConsumerState<WalkInTicketScreen> createState() => _WalkInTicketScreenState();
}

class _WalkInTicketScreenState extends ConsumerState<WalkInTicketScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  String? _serviceId;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_serviceId == null) {
      setState(() => _error = 'Veuillez choisir un service');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final repo = ref.read(ticketsRepositoryProvider);
      final ticket = await repo.createWalkInTicket(
        serviceId: _serviceId!,
        customerName: _nameCtrl.text.trim().isEmpty
            ? null
            : _nameCtrl.text.trim(),
        customerPhone: _phoneCtrl.text.trim().isEmpty
            ? null
            : _phoneCtrl.text.trim(),
      );

      if (mounted) {
        ref.invalidate(establishmentTicketsProvider(widget.establishmentId));
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ticket walk-in #${ticket['ticket_number']} créé !'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      setState(() {
        _loading = false;
        _error = mapErrorToMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final servicesAsync = ref.watch(
      servicesByEstablishmentProvider(widget.establishmentId),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Nouveau ticket (sur place)')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                servicesAsync.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (_, _) => const Text('Erreur chargement services'),
                  data: (services) {
                    final activeServices = services
                        .where((s) => s['is_active'] == true)
                        .toList();
                    return DropdownButtonFormField<String>(
                      initialValue: _serviceId,
                      decoration: const InputDecoration(
                        labelText: 'Service *',
                        border: OutlineInputBorder(),
                      ),
                      items: activeServices
                          .map(
                            (s) => DropdownMenuItem(
                              value: s['id'] as String,
                              child: Text(s['name'] as String? ?? '?'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _serviceId = v),
                      validator: (v) =>
                          v == null ? 'Choisissez un service' : null,
                    );
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nom du client (optionnel)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _phoneCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Téléphone (optionnel)',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.phone,
                ),
                const SizedBox(height: 24),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                FilledButton.icon(
                  onPressed: _loading ? null : _submit,
                  icon: _loading
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.confirmation_number),
                  label: const Text('Créer le ticket'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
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
