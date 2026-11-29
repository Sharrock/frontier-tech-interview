# DevOps Engineer Technical Assessment - 2026

## Task: Set Up CI/CD Pipeline with Azure DevOps

### Scenario

An Angular application that needs to be built, tested, containerized, and deployed using modern DevOps practices.

**Use the following sample application:**

Repository: <https://github.com/johnpapa/angular-tour-of-heroes>

## Mandatory Requirements

### Source Control

1. Create a new Azure DevOps project.
2. Import the Angular application into an Azure DevOps Git repository.
3. Configure appropriate branching and commit practices.

### CI/CD Pipeline

Create an Azure DevOps YAML pipeline that:

1. Triggers automatically on code changes.
2. Restores project dependencies.
3. Builds the Angular application.
4. Runs unit tests.
5. Publishes build artifacts.
6. Builds a Docker image.
7. Pushes the Docker image to a container registry.
8. Deploys the application to a target environment of your choice.
9. Uses versioned container images.
10. Verifies that the application is successfully running after deployment.

## Optional Enhancements

You are welcome to implement any of the following:

- Artifact versioning strategy
- Pull Request validation
- Linting and static code analysis
- Code coverage reporting
- Dependency vulnerability scanning
- Infrastructure as Code (Terraform/Bicep)
- Multi-environment deployments (Dev/Test/Prod)
- E2E test preparation or execution

You don't need to do all of these to demonstrate your ability. This list is a suggestion of ideas. You are welcome to implement alternative solutions or improvements.

---

*Converted from `DevOps-Test - 2026 v1.0.htm` (original authored by Alexander Chesnokov, 2 pages, ~231 words).*
