# Charger-Grant-Compliance

**Anti-fraud for subsidized chargers via geo and uptime proofs**

## Overview

Charger-Grant-Compliance is a blockchain-based compliance system designed to prevent fraud in government-subsidized electric vehicle (EV) charging infrastructure programs. The system ensures that grant recipients operate legitimate charging stations by requiring cryptographic proofs of physical location and operational uptime.

## Problem Statement

Government subsidies for EV charging infrastructure are vulnerable to fraud:
- Fake installations claiming subsidies without deploying actual hardware
- Non-operational chargers receiving ongoing funding
- Geographic misrepresentation (claiming deployment in underserved areas)
- Minimal operation to meet bare minimum requirements

## Solution

This project implements three interconnected smart contracts that create an immutable audit trail for subsidized chargers:

### 1. **geo-proof** Contract
Validates and records GPS coordinates and network triangulation data to prove physical deployment location. Each charger must submit cryptographic attestations of its geographic position, preventing fraudulent claims about deployment locations.

### 2. **uptime-auditor** Contract
Implements a challenge-response system where chargers must respond to random heartbeat challenges to prove operational status. Failed challenges result in compliance violations and potential subsidy suspension.

### 3. **grant-disburser** Contract
Manages milestone-based fund releases tied to verified compliance metrics. Funds are only disbursed when chargers maintain proven location and uptime requirements, automating the grant compliance process.

## Key Features

- **Tamper-Proof Location Verification**: Immutable geographic proof storage on-chain
- **Automated Compliance Monitoring**: Real-time uptime tracking without manual audits
- **Milestone-Based Disbursement**: Smart contract automation of fund release based on performance
- **Transparency**: Public auditability of all compliance data
- **Cost Efficiency**: Reduces administrative overhead for grant programs

## Architecture

```
┌─────────────────┐
│  Charger Device │
│  (GPS + Network)│
└────────┬────────┘
         │
         ▼
┌─────────────────┐      ┌──────────────────┐
│  geo-proof      │◄─────┤ uptime-auditor   │
│  Contract       │      │  Contract        │
└────────┬────────┘      └────────┬─────────┘
         │                        │
         └───────────┬────────────┘
                     ▼
         ┌──────────────────────┐
         │  grant-disburser     │
         │  Contract            │
         └──────────────────────┘
```

## Use Cases

1. **Municipal EV Programs**: Cities can verify that subsidized chargers are actually deployed in target neighborhoods
2. **Rural Electrification**: Confirm charger installation in underserved areas
3. **Fleet Infrastructure**: Corporate fleet charging subsidies with verified uptime
4. **Highway Corridor Programs**: Ensure interstate charging coverage commitments are met

## Technology Stack

- **Blockchain**: Stacks blockchain (Clarity smart contracts)
- **Language**: Clarity (.clar)
- **Development Tool**: Clarinet
- **Testing**: Clarinet testing framework

## Getting Started

### Prerequisites

```bash
# Install Clarinet
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64.tar.gz | tar xz
```

### Installation

```bash
# Clone the repository
git clone https://github.com/jxnddjdjd-hash/Charger-Grant-Compliance.git

# Navigate to project directory
cd Charger-Grant-Compliance

# Check contracts
clarinet check

# Run tests
clarinet test
```

## Contract Specifications

### geo-proof
- Records GPS coordinates (latitude, longitude)
- Stores network triangulation attestations
- Validates location data integrity
- Maintains location history per charger

### uptime-auditor
- Issues random heartbeat challenges
- Records response times and success rates
- Calculates uptime percentages
- Flags compliance violations

### grant-disburser
- Defines milestone criteria
- Verifies compliance before disbursement
- Releases funds automatically when milestones are met
- Maintains disbursement history

## Security Considerations

- All location proofs use cryptographic signatures
- Challenge-response system prevents replay attacks
- Milestone criteria are immutable once set
- Multi-signature options for high-value disbursements

## Future Enhancements

- Integration with IoT device attestation protocols
- Machine learning for anomaly detection in uptime patterns
- Cross-chain bridge for multi-blockchain grant programs
- Mobile app for charger operators to monitor compliance

## Contributing

Contributions are welcome! Please submit pull requests with:
- Clear description of changes
- Updated tests
- Documentation updates

## License

MIT License

## Contact

For questions or support, please open an issue on GitHub.

---

**Disclaimer**: This is a prototype system. Production deployment requires additional security audits and regulatory compliance verification.
